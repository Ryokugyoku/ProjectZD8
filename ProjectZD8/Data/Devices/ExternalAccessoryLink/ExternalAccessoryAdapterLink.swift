#if os(iOS) || os(macOS)
import Foundation
import OSLog
import ZD8Domain

/// 登録済みBluetooth Classicアダプターの接続監視・セッション維持・送受信を担う常駐リンクです。
///
/// `ExternalAccessory` フレームワークへは直接依存せず、注入された `ExternalAccessoryLinkRole` と
/// `ExternalAccessorySessionPort` を通じて動作し、全イベントと状態遷移をメインアクター上で直列処理します。
@MainActor
final class ExternalAccessoryAdapterLink: AdapterLinkPort {
    /// リンク内部の進行段階です。
    private enum Phase: Equatable {
        /// 未開始または外部使用のため一時休止中です。
        case inactive
        /// 対象アクセサリーの接続またはプロトコル一致を待機しています。
        case awaitingAccessory
        /// `EASession` を生成して入出力ストリームの開通を待っています。
        case connecting
        /// 入出力ストリームが開通し、送受信可能です。
        case ready
        /// 終端エラーにより停止しています。
        case terminal

        /// 接続監視が稼働中の段階かどうかです。
        var isActive: Bool {
            switch self {
            case .awaitingAccessory, .connecting, .ready:
                true
            case .inactive, .terminal:
                false
            }
        }

        /// セッションを保持している段階かどうかです。
        var hasSession: Bool {
            switch self {
            case .connecting, .ready:
                true
            case .inactive, .awaitingAccessory, .terminal:
                false
            }
        }
    }

    /// リンク状態が変化したときに新しい状態を受け取る処理です。
    var stateDidChange: (@MainActor (AdapterLinkState) -> Void)?
    /// アダプターから受信したバイトを届いた順にそのまま受け取る処理です。
    var dataDidReceive: (@MainActor (Data) -> Void)?
    /// 現在のリンク状態です。
    private(set) var state: AdapterLinkState = .idle
    /// 手動接続との競合回避のために現在一時休止中かどうかです。
    private(set) var isSuspendedForExternalUse = false
    /// 接続対象として開始された既定アダプター設定です。`stop()` や不正識別子で `nil` に戻ります。
    private(set) var activePreference: DefaultAdapterPreference?
    /// 検証済みの登録済みExternalAccessoryシステム識別子です。`stop()` で `nil` に戻ります。
    private(set) var targetIdentifier: String?

    /// 接続監視とセッション生成を担うロールです。
    private let role: any ExternalAccessoryLinkRole
    /// アクセサリー公開プロトコル一覧から許可された最初のプロトコルを選ぶ照合関数です。
    private let matchingProtocol: @Sendable ([String]) -> String?
    /// 再試行回数と待機時間の上限値です。
    private let limits: BLEAdapterLinkLimits
    /// 識別子検証ポリシーです。
    private let identifierPolicy = ExternalAccessoryLinkIdentifierPolicy()
    /// 状態遷移を記録するロガーです。
    private let logger = Logger(subsystem: DiagnosticsLogSubsystem.identifier, category: "ExternalAccessoryLink")
    /// セッションオープン待ちの上限期限です。
    private let deadline: BLEAdapterLinkDeadline
    /// 呼び出し順の書き込みキューです。
    private let writeQueue: ExternalAccessoryLinkWriteQueue
    /// セッション生成・開通・送受信失敗の連続回数カウンタです。
    private var retryCounter: BLEAdapterLinkRetryCounter
    /// 内部の進行段階です。
    private var phase: Phase = .inactive
    /// アプリが前面にいるかどうかです。
    private var isForeground = false
    /// 現在管理中のセッションです。
    private var session: (any ExternalAccessorySessionPort)?
    /// 古いセッションからの遅延イベントを破棄するための世代トークンです。
    private var sessionGeneration: UInt64 = 0
    /// `start` / `stop` / `suspendForExternalUse` ごとに進み、同期コールバック再入後の上書きを防ぐ世代トークンです。
    private var linkGeneration: UInt64 = 0

    /// 監視ロール・プロトコル照合・上限値・待機手段を注入して生成します。
    ///
    /// 責務: 依存を固定し、ロールイベントおよび書き込み停滞タイムアウトの通知先を接続します。
    /// - Parameters:
    ///   - role: ExternalAccessory監視・セッション生成ロール。
    ///   - matchingProtocol: アクセサリー公開プロトコル文字列から使用プロトコルを選ぶ照合関数。
    ///   - limits: 再試行回数・オープン待機・書き込み停滞の上限値。
    ///   - sleep: 期限待ちに使う待機処理。既定はサスペンド耐性待機。テストは実時間を待たない実装を渡します。
    init(
        role: any ExternalAccessoryLinkRole,
        matchingProtocol: @escaping @Sendable ([String]) -> String?,
        limits: BLEAdapterLinkLimits = .standard,
        sleep: @escaping BLEAdapterLinkDeadline.Sleep = { try await BLEAdapterLinkMonotonicSleeper().sleep(for: $0) }
    ) {
        self.role = role
        self.matchingProtocol = matchingProtocol
        self.limits = limits
        deadline = BLEAdapterLinkDeadline(sleep: sleep)
        writeQueue = ExternalAccessoryLinkWriteQueue(completionTimeout: limits.writeCompletionTimeout, sleep: sleep)
        retryCounter = BLEAdapterLinkRetryCounter(maximumConsecutiveReconnects: limits.maximumConsecutiveReconnects)
        role.eventHandler = { [weak self] event in
            self?.handleRoleEvent(event)
        }
        writeQueue.writeDidTimeOut = { [weak self] in
            self?.handleWriteTimedOut()
        }
    }

    /// 指定された登録済みアダプターへのリンクを開始します。
    ///
    /// 責務: 既存セッションを同期的に破棄し、Classic非デモ・識別子検証後に通知監視と既接続照合を始めます。
    /// - Parameter preference: 接続対象の登録済みアダプター設定。
    func start(preference: DefaultAdapterPreference) {
        linkGeneration &+= 1
        isSuspendedForExternalUse = false
        tearDownActivity(writeError: .stopped)
        retryCounter.reset()
        guard preference.connectionTransport == .bluetoothClassic,
              !DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier(preference.systemIdentifier) else {
            activePreference = nil
            targetIdentifier = nil
            phase = .inactive
            transition(to: .idle)
            return
        }
        guard let validatedIdentifier = identifierPolicy.validatedIdentifier(from: preference.systemIdentifier) else {
            activePreference = nil
            targetIdentifier = nil
            phase = .terminal
            transition(to: .disconnected(.invalidIdentifier))
            return
        }
        activePreference = preference
        targetIdentifier = validatedIdentifier
        phase = .awaitingAccessory
        logger.info("ExternalAccessoryLink start target=\(validatedIdentifier, privacy: .public)")
        role.startMonitoring()
        reconcileConnectedAccessories()
    }

    /// 現在のリンクを停止して `idle` へ戻します。
    ///
    /// 責務: 監視停止・セッションの同期クローズ・期限解除・書き込みキュー終了を即座に完了させ未開始状態へ戻します。
    func stop() {
        linkGeneration &+= 1
        isSuspendedForExternalUse = false
        tearDownActivity(writeError: .stopped)
        activePreference = nil
        targetIdentifier = nil
        phase = .inactive
        transition(to: .idle)
    }

    /// アプリが前面にいるかどうかを常駐リンクへ伝えます。
    ///
    /// 責務: 前面復帰時に休止中・終端・接続済みでない待機中であれば接続済み一覧を再照合し通知取り逃しを補完します。
    /// - Parameter isForeground: 前面なら `true`、背面なら `false`。
    func setForeground(_ isForeground: Bool) {
        self.isForeground = isForeground
        guard isForeground, !isSuspendedForExternalUse, phase == .awaitingAccessory else { return }
        reconcileConnectedAccessories()
    }

    /// 手動接続との `EASession` 競合回避のため、非 `ready` のリンクを一時休止します。
    ///
    /// 責務: `.idle`・`.ready`・恒久終端を除く状態でのみ監視と進行中セッションを同期的に破棄し、設定を保ったまま休止します。
    func suspendForExternalUse() {
        guard !isSuspendedForExternalUse,
              activePreference != nil,
              targetIdentifier != nil,
              canSuspendForExternalUse else {
            return
        }
        linkGeneration &+= 1
        isSuspendedForExternalUse = true
        tearDownActivity(writeError: .stopped)
        phase = .inactive
        transition(to: .idle)
    }

    /// 手動接続の使用終了後に一時休止していたリンクを再開します。
    ///
    /// 責務: 休止中でかつ有効な対象設定が残っていれば、その設定で常駐リンクを再開始します。
    func resumeFromExternalUse() {
        guard isSuspendedForExternalUse else { return }
        guard let preference = activePreference else {
            isSuspendedForExternalUse = false
            return
        }
        start(preference: preference)
    }

    /// アダプターへバイト列を送信します。
    ///
    /// 責務: `ready` の時だけ書き込みキューへ渡し、呼び出し順に送り終えるまで待ちます。
    /// - Parameter data: 送信するバイト列。
    /// - Throws: `ready` でない場合は `AdapterLinkWriteError.notReady`。完了前の切断・停止・障害は対応するエラー。
    func write(_ data: Data) async throws {
        guard phase == .ready else { throw AdapterLinkWriteError.notReady }
        try await writeQueue.enqueue(data)
    }

    // MARK: - Role and session events

    /// リンクロールからのアクセサリー接続・切断イベントを処理します。
    ///
    /// 責務: 対象識別子の接続通知で待機中からセッション開始へ進め、正常切断時は再試行回数消費なしで再待機へ戻します。
    /// - Parameter event: ロールから届いた接続または切断イベント。
    private func handleRoleEvent(_ event: ExternalAccessoryLinkEvent) {
        guard !isSuspendedForExternalUse, phase.isActive, let targetIdentifier else { return }
        switch event {
        case .didConnect(let candidate):
            if candidate.systemIdentifier == targetIdentifier, phase == .awaitingAccessory {
                reconcileConnectedAccessories()
            }
        case .didDisconnect(let systemIdentifier):
            if systemIdentifier == targetIdentifier, phase.hasSession {
                handleAccessoryDisconnected()
            }
        }
    }

    /// 対象アクセサリーの正常離脱を通知し、再試行回数を消費せずに再待機へ戻します。
    ///
    /// 責務: 現セッションを同期的に解放して切断理由を通知した後、次の接続通知または前面復帰待ちへ戻します。
    private func handleAccessoryDisconnected() {
        let expectedGeneration = linkGeneration
        let expectedIdentifier = targetIdentifier
        discardSessionResources(writeError: .linkLost)
        transition(to: .disconnected(.peripheralDisconnected(errorDescription: nil)))
        guard linkGeneration == expectedGeneration,
              !isSuspendedForExternalUse,
              targetIdentifier == expectedIdentifier,
              phase.hasSession else {
            return
        }
        phase = .awaitingAccessory
        transition(to: .awaitingPeripheral)
    }

    /// セッションからのストリームイベントを処理します。
    ///
    /// 責務: 現在セッションかつ最新世代からのイベントのみを受理し、開通・受信・送信可・失敗・終端を状態遷移へ反映します。
    /// - Parameters:
    ///   - event: セッションから届いたイベント。
    ///   - source: イベント送信元セッション。
    ///   - generation: イベント送信元へ紐付けた世代トークン。
    private func handleSessionEvent(
        _ event: ExternalAccessorySessionEvent,
        from source: any ExternalAccessorySessionPort,
        generation: UInt64
    ) {
        guard let currentSession = session,
              currentSession === source,
              generation == sessionGeneration else {
            return
        }
        switch event {
        case .opened:
            becomeReady(with: currentSession)
        case .bytesReceived(let data):
            deliverReceivedBytes(data)
        case .spaceAvailable:
            if phase == .ready { writeQueue.handleReadyToSend() }
        case .failed(let errorDescription):
            handleSessionTermination(errorDescription: errorDescription)
        case .ended:
            handleSessionTermination(errorDescription: nil)
        }
    }

    /// セッション開通完了を受けて送受信可能状態へ遷移します。
    ///
    /// 責務: オープン期限解除・連続失敗数初期化・書き込みキュー有効化を行い `.ready` へ遷移します。
    /// - Parameter currentSession: 開通した現在のセッション。
    private func becomeReady(with currentSession: any ExternalAccessorySessionPort) {
        guard phase == .connecting else { return }
        deadline.cancel()
        retryCounter.reset()
        phase = .ready
        writeQueue.activate(currentSession)
        transition(to: .ready)
    }

    /// 送受信可能状態のときだけ受信バイトを上位へ転送します。
    ///
    /// 責務: `.ready` 段階での受信データだけを `dataDidReceive` へ引き渡します。
    /// - Parameter data: セッションから受信したバイト列。
    private func deliverReceivedBytes(_ data: Data) {
        guard phase == .ready else { return }
        dataDidReceive?(data)
    }

    /// 接続済みアクセサリー一覧から対象を照合し、見つかり次第セッションを開始します。
    ///
    /// 責務: 対象識別子・接続状態・許可プロトコルの全てに一致する候補があればセッションを開き、無ければ待機状態へ移します。
    private func reconcileConnectedAccessories() {
        guard !isSuspendedForExternalUse, let targetIdentifier, phase == .awaitingAccessory else { return }
        for candidate in role.connectedAccessories() {
            guard candidate.isConnected,
                  candidate.systemIdentifier == targetIdentifier,
                  let protocolString = matchingProtocol(candidate.protocolStrings) else {
                continue
            }
            beginSession(systemIdentifier: candidate.systemIdentifier, protocolString: protocolString)
            return
        }
        phase = .awaitingAccessory
        transition(to: .awaitingPeripheral)
    }

    /// 指定識別子とプロトコルでセッションを生成して開通待機へ入ります。
    ///
    /// 責務: 新しいセッション世代を設定して `.connecting` へ遷移し、オープン期限監視を伴って `open()` を開始します。
    /// - Parameters:
    ///   - systemIdentifier: 対象システム識別子。
    ///   - protocolString: 使用するプロトコル文字列。
    private func beginSession(systemIdentifier: String, protocolString: String) {
        guard let openedSession = role.openSession(
            systemIdentifier: systemIdentifier,
            protocolString: protocolString
        ) else {
            handleSessionFailure(.connectionFailed(errorDescription: "Failed to create ExternalAccessory session."))
            return
        }
        sessionGeneration += 1
        let generation = sessionGeneration
        session = openedSession
        openedSession.eventHandler = { [weak self, weak openedSession] event in
            guard let self, let openedSession else { return }
            self.handleSessionEvent(event, from: openedSession, generation: generation)
        }
        phase = .connecting
        transition(to: .connecting)
        guard sessionGeneration == generation, phase == .connecting else {
            return
        }
        deadline.arm(after: limits.discoveryStepTimeout) { [weak self] in
            guard let self, self.phase == .connecting, self.sessionGeneration == generation else { return }
            self.logger.error("ExternalAccessoryLink session open timed out")
            self.handleSessionFailure(.connectionFailed(errorDescription: "ExternalAccessory session open timed out."))
        }
        openedSession.open()
    }

    // MARK: - Failure and cleanup

    /// 書き込みが期限内に進まなかったことをリンク障害として処理します。
    ///
    /// 責務: `ready` 中の送信停滞をセッション障害として扱い、セッションを閉じて再接続手順へ進めます。
    private func handleWriteTimedOut() {
        guard phase == .ready else { return }
        logger.error("ExternalAccessoryLink write did not complete in time; reconnecting")
        handleSessionFailure(.writeTimedOut)
    }

    /// セッションの予期せぬエラー・終端通知を現在の段階に応じた失敗理由へ変換します。
    ///
    /// 責務: 開通待ち中は `connectionFailed`、送受信中は `peripheralDisconnected` として連続失敗判定へ渡します。
    /// - Parameter errorDescription: ストリームから通知されたエラー説明。
    private func handleSessionTermination(errorDescription: String?) {
        switch phase {
        case .connecting:
            handleSessionFailure(.connectionFailed(errorDescription: errorDescription))
        case .ready:
            handleSessionFailure(.peripheralDisconnected(errorDescription: errorDescription))
        case .inactive, .awaitingAccessory, .terminal:
            return
        }
    }

    /// セッション生成・開通・送受信中の失敗を処理し、上限内なら再照合、超過時は終端へ移します。
    ///
    /// 責務: 失敗理由を通知した上で連続失敗を計数し、上限超過時は `retryLimitExceeded` で停止させます。
    /// - Parameter reason: 切断・失敗理由。
    private func handleSessionFailure(_ reason: AdapterLinkDisconnectReason) {
        let expectedGeneration = linkGeneration
        let expectedPhase = phase
        discardSessionResources(writeError: .linkLost)
        transition(to: .disconnected(reason))
        guard linkGeneration == expectedGeneration,
              !isSuspendedForExternalUse,
              phase == expectedPhase,
              phase.isActive else {
            return
        }
        guard retryCounter.recordFailure() else {
            tearDownActivity(writeError: .linkLost)
            phase = .terminal
            transition(to: .disconnected(.retryLimitExceeded))
            return
        }
        phase = .awaitingAccessory
        reconcileConnectedAccessories()
    }

    /// 監視と進行中のセッション・期限・書き込み待ちを同期的に破棄します。
    ///
    /// 責務: ロール監視の停止とセッション資源の解放を `@MainActor` 上で即座に完了させます。
    /// - Parameter writeError: 待機中の書き込みへ返すエラー。
    private func tearDownActivity(writeError: AdapterLinkWriteError) {
        discardSessionResources(writeError: writeError)
        role.stopMonitoring()
    }

    /// 進行中の期限・書き込みキュー・セッションを同期的に解放します。
    ///
    /// 責務: 世代番号を進めて古いイベントを遮断し、現セッションのクローズと書き込み待ち失敗を完了させます。
    /// - Parameter writeError: 待機中の書き込みへ返すエラー。
    private func discardSessionResources(writeError: AdapterLinkWriteError) {
        deadline.cancel()
        writeQueue.failAll(with: writeError)
        sessionGeneration += 1
        if let currentSession = session {
            currentSession.eventHandler = nil
            currentSession.close()
            session = nil
        }
    }

    /// 状態を更新して通知します。
    ///
    /// 責務: 状態が変わった時だけ保持値を更新し、ログ出力と `stateDidChange` 通知を行います。
    /// - Parameter newState: 新しいリンク状態。
    private func transition(to newState: AdapterLinkState) {
        guard newState != state else { return }
        let oldState = state
        state = newState
        logger.info("ExternalAccessoryLink \(String(describing: oldState), privacy: .public) -> \(String(describing: newState), privacy: .public)")
        stateDidChange?(newState)
    }

    /// 現在のリンク状態が手動接続による一時休止の対象となるかどうかです。
    private var canSuspendForExternalUse: Bool {
        switch state {
        case .awaitingPeripheral, .connecting, .discovering:
            true
        case let .disconnected(reason):
            reason != .unknownUARTProfile && reason != .invalidIdentifier
        case .idle, .ready:
            false
        }
    }
}
#endif
