import Foundation
import Observation
import ZD8Domain

/// 接続セッションの開始、車両関連付け、観測VIN記録、終了を永続化へ結び付けます。
///
/// プロセス復帰時に未終了だったセッションは `RecoverRelaunchedConnectionSessionUseCase` で処理し、猶予内なら
/// 続行可能なセッションとして保持します(`activeSession` にはしません)。次の接続開始で同じ車両が確定し、
/// その時点でも猶予内(実時間)なら同じセッションを続け、そうでなければ続行可能だったセッションを終了して新規に開始します。
/// 未登録車両の接続(`vehicleUnregistered`)では、続行可能なセッションも車両なしの場合だけ続けます(`ConnectionSessionResumptionMatcher`)。
/// 取得の一時停止中はLiveTelemetryから終了が通知されないため、セッションは終了扱いになりません。
/// アカウントが変わった(サインアウトした)時点で開いていたセッションは、取得の終了通知(`endRequested`)を待って、
/// その理由(サインアウトなら `accountSignedOut`)で終了します。終了通知が来ないまま次にアカウントが変わった場合は、
/// アカウントが変わった時刻を終了時刻として `accountSignedOut` で終了します。
@MainActor
@Observable
final class ConnectionSessionLifecycleModel {
    /// 現在接続中として管理しているセッションです。
    private(set) var activeSession: ConnectionSession?
    /// 直近に通常終了した接続セッションです。Live Activity 等の終了時刻・車両参照に使い、アカウント変更や次セッション開始で消去します。
    private(set) var lastEndedSession: ConnectionSession?
    /// アカウントが変わった時点で開いていて、取得の終了通知を待っているセッションと、アカウントが変わった時刻です。
    @ObservationIgnored private var sessionAwaitingEndAfterAccountChange: (session: ConnectionSession, changedAt: Date)?
    /// セッションの永続化境界です。
    @ObservationIgnored private let repository: any ConnectionSessionRepository
    /// 未デコードOBD応答の永続化境界です。取得記録はチャンク単位の保存へ移ったため、現在は読み書きしません。
    @ObservationIgnored private let rawLogRepository: (any ConnectionSessionRawLogRepository)?
    /// sessionと取得証拠を部分成功なしで終了・回復する境界です。
    @ObservationIgnored private let acquisitionTerminationRepository: (any ConnectionSessionAcquisitionTerminationRepository)?
    /// 現在日時を生成する注入済み処理です。
    @ObservationIgnored private let now: () -> Date
    /// 新規セッションIDを生成する注入済み処理です。
    @ObservationIgnored private let makeID: () -> ConnectionSessionID
    /// 新しいセッションへ固定する現在端末情報です。
    @ObservationIgnored private let acquisitionDevice: ConnectionSessionAcquisitionDevice?
    /// 履歴の再読込が必要になったことを通知する処理です。
    @ObservationIgnored private let historyDidChange: @MainActor () -> Void
    /// 終了済みセッションのiCloudアップロード要求を通知する処理です。
    @ObservationIgnored private let endedSessionUploadRequested: @MainActor (ConnectionSession) -> Void
    /// 自動アップロード設定に関係なく、セッションの終了を保存できたことを通知する処理です。
    @ObservationIgnored private let sessionEndPersisted: @MainActor (ConnectionSession) -> Void
    /// 終了確定セッションの走行KPIをバックグラウンド集計する狭い非同期クロージャです。
    @ObservationIgnored private let computeDrivingKPI: (@MainActor (ConnectionSession) async -> ConnectionSession?)?
    /// バックグラウンド集計完了後に更新済みセッションを通知する処理です。
    @ObservationIgnored private let drivingKPIComputed: @MainActor (ConnectionSession) -> Void
    /// 現在実行中の終了後KPI集計タスクをセッションID単位で保持します。
    @ObservationIgnored private var kpiComputationTasks: [ConnectionSessionID: (token: UUID, task: Task<Void, Never>)] = [:]
    /// 終了確定後にバッチ証拠から実測取得負荷要約を算出・保存するコーディネータです。
    @ObservationIgnored private let loadSummaryFlow: ConnectionSessionLoadSummaryFlow?
    /// 現在のAppleアカウント識別子です。
    @ObservationIgnored private var accountIdentifier: String?
    /// セッション終了時にiCloudアップロードを要求するかを示します。
    @ObservationIgnored private var automaticUploadEnabled: Bool
    /// 現在セッションの走行距離差分へ採用している累積距離取得元です。
    @ObservationIgnored private var selectedDistanceSource: ConnectionSessionDistanceSource?
    /// プロセス復帰時の未終了セッションを処理するuse caseです。未設定なら従来どおりアカウント単位で異常終了します。
    @ObservationIgnored private let recoverRelaunchedSession: RecoverRelaunchedConnectionSessionUseCase?
    /// プロセス復帰後に続行可能として保持しているセッションです。
    @ObservationIgnored private var resumableSession: ConnectionSession?
    /// 続行可能なセッションの最後にcommitしたRawの観測時刻です。
    @ObservationIgnored private var resumableLastCommittedAt: Date?
    /// 接続開始を受け、続行するかを車両の確定まで保留しているかどうかです。
    @ObservationIgnored private var isAwaitingResumeDecision = false
    /// 続行可能なセッションを次の接続で続けるかの判定です。
    @ObservationIgnored private let resumptionMatcher = ConnectionSessionResumptionMatcher()

    /// セッション保存先と副作用依存を固定して生成します。
    ///
    /// 責務: 接続ライフサイクル操作を1件のセッション永続化境界へ結び付けます。
    /// - Parameters:
    ///   - repository: セッションの保存と取得を行う境界。
    ///   - rawLogRepository: 数値化前のOBD応答を追記する境界。
    ///   - acquisitionTerminationRepository: sessionと取得証拠を部分成功なしで終了・回復する境界。
    ///   - now: 開始日時と終了日時を生成する処理。
    ///   - makeID: 新しいセッションIDを生成する処理。省略時はUUIDを生成します。
    ///   - acquisitionDevice: 新しいセッションへ固定する現在端末情報。
    ///   - historyDidChange: 保存後に履歴再読込を通知する処理。
    ///   - automaticUploadEnabled: 終了時のiCloud自動アップロード初期値。
    ///   - endedSessionUploadRequested: 自動アップロード対象の終了済みセッション通知先。
    ///   - sessionEndPersisted: 自動アップロード設定に関係なく、終了を保存できたセッションの通知先。
    ///   - recoverRelaunchedSession: プロセス復帰時の未終了セッションを処理するuse case。
    ///   - computeDrivingKPI: 終了確定後に走行KPIをバックグラウンド集計する非同期クロージャ。
    ///   - drivingKPIComputed: 走行KPI集計完了時に更新済みセッションを受け取る通知先。
    init(
        repository: any ConnectionSessionRepository,
        rawLogRepository: (any ConnectionSessionRawLogRepository)? = nil,
        acquisitionTerminationRepository: (any ConnectionSessionAcquisitionTerminationRepository)? = nil,
        now: @escaping () -> Date = Date.init,
        makeID: (() -> ConnectionSessionID)? = nil,
        acquisitionDevice: ConnectionSessionAcquisitionDevice? = nil,
        historyDidChange: @escaping @MainActor () -> Void = {},
        automaticUploadEnabled: Bool = false,
        endedSessionUploadRequested: @escaping @MainActor (ConnectionSession) -> Void = { _ in },
        sessionEndPersisted: @escaping @MainActor (ConnectionSession) -> Void = { _ in },
        recoverRelaunchedSession: RecoverRelaunchedConnectionSessionUseCase? = nil,
        computeDrivingKPI: (@MainActor (ConnectionSession) async -> ConnectionSession?)? = nil,
        drivingKPIComputed: (@MainActor (ConnectionSession) -> Void)? = nil,
        loadSummaryFlow: ConnectionSessionLoadSummaryFlow? = nil
    ) {
        self.repository = repository
        self.rawLogRepository = rawLogRepository
        self.acquisitionTerminationRepository = acquisitionTerminationRepository
        self.now = now
        self.makeID = makeID ?? { ConnectionSessionID() }
        self.acquisitionDevice = acquisitionDevice
        self.historyDidChange = historyDidChange
        self.automaticUploadEnabled = automaticUploadEnabled
        self.endedSessionUploadRequested = endedSessionUploadRequested
        self.sessionEndPersisted = sessionEndPersisted
        self.recoverRelaunchedSession = recoverRelaunchedSession
        self.computeDrivingKPI = computeDrivingKPI
        self.drivingKPIComputed = drivingKPIComputed ?? { _ in historyDidChange() }
        self.loadSummaryFlow = loadSummaryFlow
    }

    /// 進行中の終了後走行KPI集計タスクを取り消します。
    deinit {
        kpiComputationTasks.values.forEach { $0.task.cancel() }
    }

    /// 型付き操作をセッション永続化へ変換します。
    ///
    /// 責務: 1件のLogging操作を対応するライフサイクル変更へ振り分けます。
    /// - Parameter action: AppまたはApplicationから通知された操作。
    func send(_ action: ConnectionSessionLifecycleAction) {
        switch action {
        case let .accountIdentifierChanged(identifier): activateAccount(identifier)
        case let .automaticUploadChanged(isEnabled): automaticUploadEnabled = isEnabled
        case .startRequested: startSession()
        case let .vehicleResolved(vehicle): bindVehicle(vehicle)
        case let .vinObserved(vin): recordObservedVIN(vin)
        case .vehicleUnregistered: if isAwaitingResumeDecision { resolveResumption(forVehicleID: nil) }
        case let .unregisteredVehicleRegistered(vehicle): bindLaterRegisteredVehicle(vehicle)
        case let .observedVINVehicleRegistered(vehicle): bindVehicleMatchingObservedVIN(vehicle)
        case let .distanceObserved(observation): recordDistance(observation)
        case let .endRequested(reason, endedAt): endSession(reason: reason, endedAt: endedAt)
        }
    }

    /// 新しいアカウントを有効化し、残存中セッションを異常終了へ閉じます。
    ///
    /// 責務: 1件のアカウント変更をセッション保存範囲と再起動回復へ反映します。開いていたセッションは取得の終了通知を待つ側へ移します。
    /// - Parameter identifier: 新しいAppleアカウント識別子。
    private func activateAccount(_ identifier: String?) {
        guard identifier != accountIdentifier else { return }
        holdActiveSessionForAccountChange()
        cancelPendingDrivingKPIComputations()
        accountIdentifier = identifier
        activeSession = nil
        lastEndedSession = nil
        selectedDistanceSource = nil
        clearResumableSession()
        guard let identifier, !identifier.isEmpty else { return }
        do {
            let unfinished = try repository.sessions(for: identifier).filter { $0.endedAt == nil }
            guard !unfinished.isEmpty else { return }
            let recoveredAt = now()
            let endedSessions: [ConnectionSession]
            if let recoverRelaunchedSession {
                endedSessions = try recoverRelaunched(unfinished, using: recoverRelaunchedSession, at: recoveredAt)
            } else if let acquisitionTerminationRepository {
                endedSessions = try acquisitionTerminationRepository.recoverInterruptedSessionAcquisitions(
                    for: identifier,
                    recoveredAt: recoveredAt
                )
            } else {
                endedSessions = try unfinished.map { session in
                    var ended = session
                    ended.endedAt = recoveredAt
                    ended.endReason = .unexpectedTermination
                    try repository.save(ended)
                    return ended
                }
            }
            if !endedSessions.isEmpty { historyDidChange() }
            endedSessions.forEach(notifySessionEndPersisted)
        } catch {
            return
        }
    }

    /// プロセス復帰時の未終了セッションを処理し、終了したものを返します。
    ///
    /// 責務: 各セッションを続行可能か終了かへ振り分け、続行可能なものは最も新しい1件だけを保持して残りを終了します。
    /// - Parameters:
    ///   - unfinished: プロセス復帰時に未終了だったセッション。
    ///   - useCase: プロセス復帰を処理するuse case。
    ///   - recoveredAt: 判定に使う実時間。
    /// - Returns: 終了したセッション。
    /// - Throws: 読取または保存の失敗。
    private func recoverRelaunched(
        _ unfinished: [ConnectionSession],
        using useCase: RecoverRelaunchedConnectionSessionUseCase,
        at recoveredAt: Date
    ) throws -> [ConnectionSession] {
        var ended: [ConnectionSession] = []
        for session in unfinished.sorted(by: { $0.startedAt < $1.startedAt }) {
            switch try useCase.recover(session, now: recoveredAt) {
            case let .ended(endedSession):
                ended.append(endedSession)
            case let .resumable(resumable, lastCommittedAt):
                if let previous = resumableSession, let previousAt = resumableLastCommittedAt {
                    ended.append(try useCase.end(previous, lastCommittedAt: previousAt, now: recoveredAt))
                }
                resumableSession = resumable
                resumableLastCommittedAt = lastCommittedAt
            }
        }
        return ended
    }

    /// アカウントが変わる時点で開いているセッションを、取得の終了通知を待つ側へ移します。
    ///
    /// 責務: 前のアカウント変更から終了通知を待っていたセッションがあれば、その変更の時刻で `accountSignedOut` として先に終え、
    /// 現在のセッションを今の時刻とともに待つ側へ移します(終了通知は取得の停止の後に非同期で届くため)。
    private func holdActiveSessionForAccountChange() {
        if let awaiting = sessionAwaitingEndAfterAccountChange {
            sessionAwaitingEndAfterAccountChange = nil
            _ = finish(awaiting.session, reason: .accountSignedOut, endedAt: awaiting.changedAt)
        }
        guard let activeSession else { return }
        sessionAwaitingEndAfterAccountChange = (activeSession, now())
    }

    /// 続行可能として保持しているセッションを手放します。
    ///
    /// 責務: 保存済みの状態を変えずに、続行可能なセッションの保持と保留中の判定を消します。
    private func clearResumableSession() {
        resumableSession = nil
        resumableLastCommittedAt = nil
        isAwaitingResumeDecision = false
    }

    /// 現在アカウントへ新しい未終了セッションを保存します。
    ///
    /// 責務: 1回のHOME接続開始を新規セッションとして永続化します。続行可能なセッションがあれば、
    /// 続けるかの判定を車両の確定まで保留します。
    private func startSession() {
        guard let accountIdentifier, !accountIdentifier.isEmpty else { return }
        if activeSession != nil { endSession(reason: .superseded) }
        if resumableSession != nil {
            isAwaitingResumeDecision = true
            return
        }
        createSession(for: accountIdentifier)
    }

    /// 新しい未終了セッションを保存して現在セッションにします。
    ///
    /// 責務: 1件の新規セッションを永続化し、保存できなければ現在セッションを持たない状態にします。
    /// - Parameter accountIdentifier: セッションを所有するアカウント識別子。
    private func createSession(for accountIdentifier: String) {
        let session = ConnectionSession(
            id: makeID(),
            accountIdentifier: accountIdentifier,
            startedAt: now(),
            acquisitionDevice: acquisitionDevice
        )
        do {
            try repository.save(session)
            lastEndedSession = nil
            activeSession = session
            selectedDistanceSource = nil
            historyDidChange()
        } catch {
            activeSession = nil
        }
    }

    /// 確定した登録車両を現在の未終了セッションへ保存します。
    ///
    /// 責務: 1台の登録車両スナップショットを現在セッションへ関連付けます。続行の判定を保留していれば先に判定します。
    /// - Parameter vehicle: 接続対象として確定した登録車両。
    private func bindVehicle(_ vehicle: VehicleProfile) {
        if isAwaitingResumeDecision { resolveResumption(forVehicleID: vehicle.id) }
        guard var session = activeSession else { return }
        session.vehicle = ConnectionSessionVehicle(profile: vehicle)
        do {
            try repository.save(session)
            activeSession = session
            historyDidChange()
        } catch {
            return
        }
    }

    /// 車両未確定の現在セッションへ観測VINを保存します。
    ///
    /// 責務: 1件の観測VINを、車両確定済みでない未終了セッションだけへ関連付けます。
    /// 進行中セッションが無い、車両確定済み、VINが空白だけ、または既に同じ値の場合は何もしません。
    /// 保存に失敗した場合はメモリ上の進行中セッションを変更しません。
    /// - Parameter vin: 車両ECUから読み取ったVIN。前後の空白は保存前に除きます。
    private func recordObservedVIN(_ vin: String) {
        guard var session = activeSession, session.vehicle == nil,
              let normalized = ConnectionSession.normalizedObservedVIN(vin),
              session.observedVIN != normalized else { return }
        session.observedVIN = normalized
        do {
            try repository.save(session)
            activeSession = session
            historyDidChange()
        } catch {
            return
        }
    }

    /// 車両なしで始めた現在セッションへ、途中で登録された車両を関連付けます。
    ///
    /// 責務: 現在セッションに車両が無い場合だけ車両を保存します。取得対象とセグメントは変えません。
    /// - Parameter vehicle: 車両なしの接続中に登録された車両。
    private func bindLaterRegisteredVehicle(_ vehicle: VehicleProfile) {
        guard activeSession?.vehicle == nil else { return }
        bindVehicle(vehicle)
    }

    /// 登録された車両のVINが現在セッションの観測VINと一致する場合に、その車両を現在セッションへ関連付けます。
    ///
    /// 責務: 観測VINによる保存済みセッションへの紐付けと同じ規則(前後の空白を除き、大文字小文字を区別しない)で
    /// 一致を確かめ、一致した時だけ途中登録の関連付けへ合流します。メモリ上の現在セッションにも車両を入れることで、
    /// 以後の保存(距離・終了)が車両なしの値で上書きしないようにします。
    /// - Parameter vehicle: 新規登録された車両。
    private func bindVehicleMatchingObservedVIN(_ vehicle: VehicleProfile) {
        guard let observedVIN = activeSession?.observedVIN,
              let vehicleVIN = ConnectionSession.normalizedObservedVIN(vehicle.vin),
              observedVIN.caseInsensitiveCompare(vehicleVIN) == .orderedSame else { return }
        bindLaterRegisteredVehicle(vehicle)
    }

    /// 続行可能なセッションを続けるか、終了して新規に開始するかを決めます。
    ///
    /// 責務: 車両が一致(どちらも車両なしを含む)し実時間の猶予内なら続行可能なセッションを現在セッションにし、
    /// それ以外は終了して新規セッションを保存します。
    /// - Parameter vehicleID: 接続対象として確定した登録車両のID。未登録車両なら `nil`。
    private func resolveResumption(forVehicleID vehicleID: VehicleID?) {
        isAwaitingResumeDecision = false
        guard let resumable = resumableSession, let lastCommittedAt = resumableLastCommittedAt,
              let accountIdentifier, !accountIdentifier.isEmpty else { return }
        clearResumableSession()
        let decidedAt = now()
        if resumptionMatcher.canResume(
            resumableVehicleID: resumable.vehicle?.id,
            connectingVehicleID: vehicleID,
            lastCommittedAt: lastCommittedAt,
            now: decidedAt
        ) {
            lastEndedSession = nil
            activeSession = resumable
            selectedDistanceSource = nil
            historyDidChange()
            return
        }
        if let recoverRelaunchedSession {
            do {
                let ended = try recoverRelaunchedSession.end(resumable, lastCommittedAt: lastCommittedAt, now: decidedAt)
                historyDidChange()
                notifySessionEndPersisted(ended)
            } catch {
                // 終了を保存できなかったセッションは未終了のまま残り、次のアカウント有効化(プロセス復帰の処理)で
                // 猶予切れとして終了します。新しい接続はそれと独立に記録します。
            }
        }
        createSession(for: accountIdentifier)
    }

    /// 優先順位を満たす累積距離の先頭値と最新値を現在セッションへ保存します。
    ///
    /// 責務: 1件の有効な累積距離観測を取得元の優先順位に従ってセッション差分境界へ反映します。
    /// - Parameter observation: 取得元とキロメートル値を保持する累積距離観測。
    private func recordDistance(_ observation: ConnectionSessionDistanceObservation) {
        guard observation.kilometers.isFinite, observation.kilometers >= 0,
              var session = activeSession else { return }
        if let selectedDistanceSource,
           observation.source != selectedDistanceSource,
           !observation.source.hasPriority(over: selectedDistanceSource) {
            return
        }
        if observation.source != selectedDistanceSource {
            session.startingOdometerKilometers = observation.kilometers
            session.endingOdometerKilometers = observation.kilometers
            session.distanceSourceModelCode = observation.vehicleModelCode
        } else {
            guard session.endingOdometerKilometers != observation.kilometers else { return }
            session.endingOdometerKilometers = observation.kilometers
            session.distanceSourceModelCode = observation.vehicleModelCode
        }
        do {
            try repository.save(session)
            activeSession = session
            selectedDistanceSource = observation.source
            historyDidChange()
        } catch {
            return
        }
    }

    /// 現在セッション(無ければアカウントの変化で終了通知を待っているセッション)へ終了日時と原因を保存します。
    ///
    /// 責務: 1件の未終了セッションを指定原因で終端状態へ遷移させます。保存に失敗したセッションは元の保持先に残します。
    /// - Parameters:
    ///   - reason: セッションが終了した直接原因。
    ///   - requestedEndedAt: 終了時刻。猶予切れでは最後に受信した時刻。`nil` なら処理した時刻を使います。
    private func endSession(reason: ConnectionSessionEndReason, endedAt requestedEndedAt: Date? = nil) {
        if let currentSession = activeSession {
            guard let ended = finish(currentSession, reason: reason, endedAt: requestedEndedAt) else { return }
            lastEndedSession = ended
            activeSession = nil
            selectedDistanceSource = nil
        } else if let awaiting = sessionAwaitingEndAfterAccountChange {
            guard finish(awaiting.session, reason: reason, endedAt: requestedEndedAt) != nil else { return }
            sessionAwaitingEndAfterAccountChange = nil
        }
    }

    /// 1件のセッションへ終了日時と原因を保存し、保存できたことを通知します。
    ///
    /// 責務: 取得証拠と一緒に終了を保存し、履歴の再読込・終了の保存の通知・自動アップロードの要求を行います。
    /// - Parameters:
    ///   - session: 終える未終了セッション。
    ///   - reason: セッションが終了した直接原因。
    ///   - requestedEndedAt: 終了時刻。開始より前なら開始時刻、`nil` なら処理した時刻を使います。
    /// - Returns: 保存できた終了済みセッション。保存に失敗した場合は `nil`。
    private func finish(_ session: ConnectionSession, reason: ConnectionSessionEndReason, endedAt requestedEndedAt: Date?) -> ConnectionSession? {
        let endedAt = requestedEndedAt.map { max($0, session.startedAt) } ?? now()
        do {
            let ended: ConnectionSession
            if let acquisitionTerminationRepository {
                ended = try acquisitionTerminationRepository.finishSessionAcquisition(session, endedAt: endedAt, reason: reason)
            } else {
                var saved = session
                saved.endedAt = endedAt
                saved.endReason = reason
                try repository.save(saved)
                ended = saved
            }
            historyDidChange()
            notifySessionEndPersisted(ended)
            return ended
        } catch {
            return nil
        }
    }

    /// 進行中の終了後走行KPI集計タスクをすべて取り消し、古い世代の結果反映を無効化します。
    ///
    /// 責務: アカウント切替・サインアウト・削除ドレイン時にバックグラウンドKPI計算を即時停止させます。
    func cancelPendingDrivingKPIComputations() {
        let entries = Array(kpiComputationTasks.values)
        kpiComputationTasks.removeAll()
        entries.forEach { $0.task.cancel() }
        loadSummaryFlow?.cancelAll()
    }

    /// 実行中の終了後走行KPI集計タスクがすべて完了するまで待機します（テスト用）。
    ///
    /// 責務: 現在管理中の全KPI集計タスクの終了を待ち合わせます。
    func waitUntilDrivingKPIComputationsIdle() async {
        while let (sessionID, entry) = kpiComputationTasks.first {
            await entry.task.value
            if kpiComputationTasks[sessionID]?.token == entry.token {
                kpiComputationTasks.removeValue(forKey: sessionID)
            }
        }
        await loadSummaryFlow?.waitUntilIdle()
    }

    /// 終了確定の通知・自動アップロード要求・走行KPIバックグラウンド集計を起動します。
    ///
    /// 責務: `finish` / 復帰終了 / `resolveResumption` の全3経路から共通して終了後処理と世代保護付きKPI集計を起動します。
    /// - Parameter ended: 終了日時が確定した接続セッション。
    private func notifySessionEndPersisted(_ ended: ConnectionSession) {
        sessionEndPersisted(ended)
        if automaticUploadEnabled { endedSessionUploadRequested(ended) }
        loadSummaryFlow?.schedule(for: ended, activeAccountIdentifier: accountIdentifier)
        guard let computeDrivingKPI, ended.accountIdentifier == accountIdentifier else { return }
        kpiComputationTasks[ended.id]?.task.cancel()
        let sessionID = ended.id
        let token = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            let updated = await computeDrivingKPI(ended)
            guard !Task.isCancelled, self.kpiComputationTasks[sessionID]?.token == token else { return }
            self.kpiComputationTasks.removeValue(forKey: sessionID)
            if let updated, updated.drivingKPI != nil {
                self.drivingKPIComputed(updated)
            }
        }
        kpiComputationTasks[sessionID] = (token: token, task: task)
    }
}
