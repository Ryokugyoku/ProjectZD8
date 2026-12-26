import Foundation
import Observation
import ZD8Domain

/// セッション詳細画面における取得負荷要約の表示状態とRawログ遅延推定のライフサイクルを管理します。
///
/// - 既に `acquisitionLoadSummary` が存在するセッションでは UseCase を呼ばず即座に `.loaded` を返します。
/// - ローカル Raw を保持する終了済み未集計セッションのみバックグラウンドで遅延推定し、完了後は `onSummaryComputed` で一覧を非破壊更新します。
/// - ローカル Raw 不在（`.removed`）時は無断の CloudKit ダウンロードを行わず `.unavailableLocalRaw` とします。
/// - アカウント切替時は「タスク取消・世代更新 → メモリ状態消去 → 新アカウント反映」の順序を厳守し、別アカウント状態の残留を防ぎます。
@Observable
final class ConnectionSessionAcquisitionLoadModel {
    /// 画面へ公開する現在の取得負荷要約状態です。
    private(set) var state = ConnectionSessionAcquisitionLoadState()

    /// 取得負荷要約をRawログから推定・永続化する処理です。
    @ObservationIgnored private let computeSummary: @MainActor (ConnectionSession) async throws -> ConnectionSession
    /// 遅延推定で得られた最新セッションを一覧状態等へ非破壊反映する通知先です。
    @ObservationIgnored private let onSummaryComputed: (@MainActor (ConnectionSession) -> Void)?
    /// サインイン中のアカウント識別子です。サインアウト中は `nil` です。
    @ObservationIgnored private var accountIdentifier: String?
    /// 現在表示対象としている接続セッションです。
    @ObservationIgnored private var session: ConnectionSession?
    /// アカウント確定待ちで表示を保留しているセッションです。
    @ObservationIgnored private var pendingSessionWaitingForAccount: ConnectionSession?
    /// 現在実行中の遅延負荷推定タスクです。
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// 古い世代の遅延推定結果を破棄するための世代番号です。
    @ObservationIgnored private var generation: UInt = 0

    /// 推定処理と完了通知先を固定して生成します。
    ///
    /// 責務: 取得負荷要約の遅延推定クロージャと完了通知クロージャを保持し、`.idle` 状態で初期化します。
    /// - Parameters:
    ///   - computeSummary: 対象セッションの取得負荷要約を推定・永続化する非同期処理。
    ///   - onSummaryComputed: 遅延推定完了時に更新済みセッションを一覧へ部分反映するためのコールバック。
    init(
        computeSummary: @escaping @MainActor (ConnectionSession) async throws -> ConnectionSession,
        onSummaryComputed: (@MainActor (ConnectionSession) -> Void)? = nil
    ) {
        self.computeSummary = computeSummary
        self.onSummaryComputed = onSummaryComputed
    }

    /// 実行中の遅延推定タスクを取り消します。
    deinit {
        loadTask?.cancel()
    }

    /// 画面またはアカウントスコープからの操作を処理します。
    ///
    /// 責務: アカウント変更・セッション表示・非表示の各アクションを世代管理付き状態遷移へ振り分けます。
    /// - Parameter action: 実行する型付きアクション。
    func send(_ action: ConnectionSessionAcquisitionLoadAction) {
        switch action {
        case .accountIdentifierChanged(let identifier):
            changeAccount(to: identifier)
        case .sessionShown(let session):
            show(session)
        case .sessionHidden(let sessionID):
            hide(sessionID)
        }
    }

    /// 実行中の遅延推定（置き換わったものを含む）が完了するまで待機します（テスト用）。
    ///
    /// 責務: 現在保持中の Task 完了を順に待ち、新規 Task が生じなくなるまで待機します。
    func waitUntilIdle() async {
        while let task = loadTask {
            await task.value
            if loadTask == task {
                return
            }
        }
    }

    /// アカウント識別子の変更を停止→消去→設定の順序で反映します。
    ///
    /// 責務: 進行中タスク取消と世代更新を行った上で旧アカウントのセッション・負荷要約状態を完全に消去し、新アカウントへ切り替えます。
    /// - Parameter identifier: 新しいAppleアカウント識別子（空文字はサインアウト扱い）。
    private func changeAccount(to identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else {
            return
        }
        cancelLoad()
        session = nil
        state = ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle)
        accountIdentifier = normalized
        let pending = pendingSessionWaitingForAccount
        pendingSessionWaitingForAccount = nil
        if let normalized, let pending, pending.accountIdentifier == normalized {
            show(pending)
        }
    }

    /// セッション詳細の表示を反映し、必要時のみ遅延推定を開始します。
    ///
    /// 責務: アカウント一致検証・既存負荷要約即時表示・`.removed` の無断DL防止・`.available` 時のバックグラウンド推定を振り分けます。
    /// - Parameter session: 表示対象の接続セッション。
    private func show(_ session: ConnectionSession) {
        guard let accountIdentifier else {
            cancelLoad()
            self.session = nil
            pendingSessionWaitingForAccount = session
            state = ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .waitingForAccount)
            return
        }
        pendingSessionWaitingForAccount = nil
        guard session.accountIdentifier == accountIdentifier else {
            cancelLoad()
            self.session = nil
            state = ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle)
            return
        }
        if let summary = session.acquisitionLoadSummary {
            cancelLoad()
            self.session = session
            state = ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .loaded(summary))
            return
        }
        if state.sessionID == session.id, state.phase == .loading, self.session == session {
            return
        }
        cancelLoad()
        self.session = session
        applyPhaseForUncomputedSession(session, accountIdentifier: accountIdentifier)
    }

    /// 負荷要約未保持の自アカウントセッションに対して状態決定または遅延推定開始を行います。
    ///
    /// 責務: 未終了・空Rawは `.idle`、端末退避済みは `.unavailableLocalRaw`、ローカル保持ありは遅延推定開始へ分岐します。
    /// - Parameters:
    ///   - session: 対象の接続セッション。
    ///   - accountIdentifier: 検証済みの現在アカウント識別子。
    private func applyPhaseForUncomputedSession(
        _ session: ConnectionSession,
        accountIdentifier: String
    ) {
        guard session.endedAt != nil else {
            state = ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .idle)
            return
        }
        switch session.rawLogSummary.localState {
        case .available where session.rawLogSummary.recordCount > 0:
            begin(for: session, accountIdentifier: accountIdentifier)
        case .removed:
            state = ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .unavailableLocalRaw)
        case .available, .empty:
            state = ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .idle)
        }
    }

    /// セッション詳細の非表示を反映します。
    ///
    /// 責務: 表示中セッションの非表示通知時に実行中タスクを即時キャンセルし、状態を `.idle` へ戻します。
    /// - Parameter sessionID: 閉じられたセッションID。
    private func hide(_ sessionID: ConnectionSessionID) {
        if pendingSessionWaitingForAccount?.id == sessionID {
            pendingSessionWaitingForAccount = nil
        }
        guard session?.id == sessionID || state.sessionID == sessionID else {
            return
        }
        cancelLoad()
        session = nil
        pendingSessionWaitingForAccount = nil
        state = ConnectionSessionAcquisitionLoadState(sessionID: nil, phase: .idle)
    }

    /// 新しい世代の遅延推定タスクを開始します。
    ///
    /// 責務: 状態を `.loading` に設定し、世代番号を進めて `computeSummary` を非同期実行します。
    /// - Parameters:
    ///   - session: 推定対象のセッション。
    ///   - accountIdentifier: 検証済みのアカウント識別子。
    private func begin(for session: ConnectionSession, accountIdentifier: String) {
        state = ConnectionSessionAcquisitionLoadState(sessionID: session.id, phase: .loading)
        generation &+= 1
        let currentGeneration = generation
        loadTask = Task { [weak self] in
            await self?.perform(
                session: session,
                accountIdentifier: accountIdentifier,
                generation: currentGeneration
            )
        }
    }

    /// 遅延推定を実行し、世代・アカウント・セッションが一致する場合のみ結果を反映します。
    ///
    /// 責務: 推定成功時は `.loaded` 遷移と `onSummaryComputed` 通知、キャンセル時は無変更、失敗時は `.failed` 遷移を行います。
    /// - Parameters:
    ///   - session: 推定対象のセッション。
    ///   - accountIdentifier: 開始時のアカウント識別子。
    ///   - generation: このタスクの世代番号。
    private func perform(
        session: ConnectionSession,
        accountIdentifier: String,
        generation: UInt
    ) async {
        defer { releaseTask(ifCurrent: generation) }
        do {
            let updated = try await computeSummary(session)
            applyComputedSession(
                updated,
                expectedSessionID: session.id,
                accountIdentifier: accountIdentifier,
                generation: generation
            )
        } catch is CancellationError {
            return
        } catch {
            applyComputationFailure(
                for: session.id,
                accountIdentifier: accountIdentifier,
                generation: generation
            )
        }
    }

    /// 推定完了したセッション結果を世代・アカウント一致時のみ状態へ反映します。
    ///
    /// 責務: 古い世代や別アカウントへの結果を破棄し、有効な場合のみ `.loaded` 遷移と `onSummaryComputed` 通知を行います。
    private func applyComputedSession(
        _ updated: ConnectionSession,
        expectedSessionID: ConnectionSessionID,
        accountIdentifier: String,
        generation: UInt
    ) {
        guard self.generation == generation,
              self.accountIdentifier == accountIdentifier,
              self.session?.id == expectedSessionID,
              updated.accountIdentifier == accountIdentifier else {
            return
        }
        self.session = updated
        if let summary = updated.acquisitionLoadSummary {
            state = ConnectionSessionAcquisitionLoadState(sessionID: updated.id, phase: .loaded(summary))
            onSummaryComputed?(updated)
        } else {
            state = ConnectionSessionAcquisitionLoadState(sessionID: updated.id, phase: .idle)
        }
    }

    /// 推定失敗を世代・アカウント一致時のみ `.failed` 状態へ反映します。
    ///
    /// 責務: 古い世代の失敗で現在の詳細画面表示を上書きしないよう検証した上で失敗状態にします。
    private func applyComputationFailure(
        for expectedSessionID: ConnectionSessionID,
        accountIdentifier: String,
        generation: UInt
    ) {
        guard self.generation == generation,
              self.accountIdentifier == accountIdentifier,
              self.session?.id == expectedSessionID else {
            return
        }
        state = ConnectionSessionAcquisitionLoadState(sessionID: expectedSessionID, phase: .failed)
    }

    /// 実行中のタスクをキャンセルし世代を進めます。
    ///
    /// 責務: 進行中タスクを手放してキャンセルし、遅延到達した結果を古い世代として破棄させます。
    private func cancelLoad() {
        loadTask?.cancel()
        loadTask = nil
        generation &+= 1
    }

    /// 完了したタスクが現在世代であれば参照を解放します。
    ///
    /// 責務: 新しい世代のタスクを上書き消去しないよう、世代一致時のみ `loadTask` を `nil` にします。
    /// - Parameter generation: 終了したタスクの世代番号。
    private func releaseTask(ifCurrent generation: UInt) {
        guard self.generation == generation else {
            return
        }
        loadTask = nil
    }
}
