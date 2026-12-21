import Foundation
import Observation
import ZD8Domain

/// セッション詳細画面における走行KPIの表示状態と遅延集計のライフサイクルを管理します。
///
/// - 既に `drivingKPI` が存在するセッションでは UseCase を呼ばず即座に `.loaded` を返します。
/// - ローカル Raw を保持する終了済み未集計セッションのみバックグラウンドで遅延計算し、完了後は `onKPIComputed` で一覧を非破壊更新します。
/// - ローカル Raw 不在（`.removed`）時は無断の CloudKit ダウンロードを行わず `.unavailableLocalRaw` とします。
/// - アカウント切替時は「タスク取消・世代更新 → メモリ状態消去 → 新アカウント反映」の順序を厳守し、別アカウント状態の残留を防ぎます。
@Observable
final class ConnectionSessionDrivingKPIModel {
    /// 画面へ公開する現在の走行KPI状態です。
    private(set) var state = ConnectionSessionDrivingKPIState()

    /// 走行KPIを算出・永続化する処理です。
    @ObservationIgnored private let computeKPI: @MainActor (ConnectionSession) async throws -> ConnectionSession
    /// 遅延集計で得られた最新セッションを一覧状態等へ非破壊反映する通知先です。
    @ObservationIgnored private let onKPIComputed: (@MainActor (ConnectionSession) -> Void)?
    /// サインイン中のアカウント識別子です。サインアウト中は `nil` です。
    @ObservationIgnored private var accountIdentifier: String?
    /// 現在表示対象としている接続セッションです。
    @ObservationIgnored private var session: ConnectionSession?
    /// 現在実行中の遅延KPI計算タスクです。
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// 古い世代の遅延計算結果を破棄するための世代番号です。
    @ObservationIgnored private var generation: UInt = 0

    /// 計算処理と完了通知先を固定して生成します。
    ///
    /// 責務: 走行KPIの遅延算出クロージャと完了通知クロージャを保持し、`.idle` 状態で初期化します。
    /// - Parameters:
    ///   - computeKPI: 対象セッションの走行KPIを集計・永続化する非同期処理。
    ///   - onKPIComputed: 遅延算出完了時に更新済みセッションを一覧へ部分反映するためのコールバック。
    init(
        computeKPI: @escaping @MainActor (ConnectionSession) async throws -> ConnectionSession,
        onKPIComputed: (@MainActor (ConnectionSession) -> Void)? = nil
    ) {
        self.computeKPI = computeKPI
        self.onKPIComputed = onKPIComputed
    }

    /// 実行中の遅延集計タスクを取り消します。
    deinit {
        loadTask?.cancel()
    }

    /// 画面またはアカウントスコープからの操作を処理します。
    ///
    /// 責務: アカウント変更・セッション表示・非表示の各アクションを世代管理付き状態遷移へ振り分けます。
    /// - Parameter action: 実行する型付きアクション。
    func send(_ action: ConnectionSessionDrivingKPIAction) {
        switch action {
        case .accountIdentifierChanged(let identifier):
            changeAccount(to: identifier)
        case .sessionShown(let session):
            show(session)
        case .sessionHidden(let sessionID):
            hide(sessionID)
        }
    }

    /// 実行中の遅延計算（置き換わったものを含む）が完了するまで待機します（テスト用）。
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
    /// 責務: 進行中タスク取消と世代更新を行った上で旧アカウントのセッション・KPI状態を完全に消去し、新アカウントへ切り替えます。
    /// - Parameter identifier: 新しいAppleアカウント識別子（空文字はサインアウト扱い）。
    private func changeAccount(to identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else {
            return
        }
        cancelLoad()
        session = nil
        state = ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle)
        accountIdentifier = normalized
    }

    /// セッション詳細の表示を反映し、必要時のみ遅延集計を開始します。
    ///
    /// 責務: アカウント一致検証・既存KPI即時表示・`.removed` の無断DL防止・`.available` 時のバックグラウンド算出を振り分けます。
    /// - Parameter session: 表示対象の接続セッション。
    private func show(_ session: ConnectionSession) {
        guard let accountIdentifier else {
            cancelLoad()
            self.session = nil
            state = ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .waitingForAccount)
            return
        }
        guard session.accountIdentifier == accountIdentifier else {
            cancelLoad()
            self.session = nil
            state = ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle)
            return
        }
        if let kpi = session.drivingKPI {
            cancelLoad()
            self.session = session
            state = ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .loaded(kpi))
            return
        }
        if state.sessionID == session.id, state.phase == .loading, self.session == session {
            return
        }
        cancelLoad()
        self.session = session
        applyPhaseForUncomputedSession(session, accountIdentifier: accountIdentifier)
    }

    /// KPI未保持の自アカウントセッションに対して状態決定または遅延集計開始を行います。
    ///
    /// 責務: 未終了・空Rawは `.idle`、端末退避済みは `.unavailableLocalRaw`、ローカル保持ありは遅延計算開始へ分岐します。
    /// - Parameters:
    ///   - session: 対象の接続セッション。
    ///   - accountIdentifier: 検証済みの現在アカウント識別子。
    private func applyPhaseForUncomputedSession(
        _ session: ConnectionSession,
        accountIdentifier: String
    ) {
        guard session.endedAt != nil else {
            state = ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .idle)
            return
        }
        switch session.rawLogSummary.localState {
        case .available where session.rawLogSummary.recordCount > 0:
            begin(for: session, accountIdentifier: accountIdentifier)
        case .removed:
            state = ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .unavailableLocalRaw)
        case .available, .empty:
            state = ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .idle)
        }
    }

    /// セッション詳細の非表示を反映します。
    ///
    /// 責務: 表示中セッションの非表示通知時に実行中タスクを即時キャンセルし、状態を `.idle` へ戻します。
    /// - Parameter sessionID: 閉じられたセッションID。
    private func hide(_ sessionID: ConnectionSessionID) {
        guard session?.id == sessionID || state.sessionID == sessionID else {
            return
        }
        cancelLoad()
        session = nil
        state = ConnectionSessionDrivingKPIState(sessionID: nil, phase: .idle)
    }

    /// 新しい世代の遅延集計タスクを開始します。
    ///
    /// 責務: 状態を `.loading` に設定し、世代番号を進めて `computeKPI` を非同期実行します。
    /// - Parameters:
    ///   - session: 集計対象のセッション。
    ///   - accountIdentifier: 検証済みのアカウント識別子。
    private func begin(for session: ConnectionSession, accountIdentifier: String) {
        state = ConnectionSessionDrivingKPIState(sessionID: session.id, phase: .loading)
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

    /// 遅延集計を実行し、世代・アカウント・セッションが一致する場合のみ結果を反映します。
    ///
    /// 責務: 集計成功時は `.loaded` 遷移と `onKPIComputed` 通知、キャンセル時は無変更、失敗時は `.failed` 遷移を行います。
    /// - Parameters:
    ///   - session: 集計対象のセッション。
    ///   - accountIdentifier: 開始時のアカウント識別子。
    ///   - generation: このタスクの世代番号。
    private func perform(
        session: ConnectionSession,
        accountIdentifier: String,
        generation: UInt
    ) async {
        defer { releaseTask(ifCurrent: generation) }
        do {
            let updated = try await computeKPI(session)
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

    /// 算出完了したセッション結果を世代・アカウント一致時のみ状態へ反映します。
    ///
    /// 責務: 古い世代や別アカウントへの結果を破棄し、有効な場合のみ `.loaded` 遷移と `onKPIComputed` 通知を行います。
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
        if let kpi = updated.drivingKPI {
            state = ConnectionSessionDrivingKPIState(sessionID: updated.id, phase: .loaded(kpi))
            onKPIComputed?(updated)
        } else {
            state = ConnectionSessionDrivingKPIState(sessionID: updated.id, phase: .idle)
        }
    }

    /// 算出失敗を世代・アカウント一致時のみ `.failed` 状態へ反映します。
    ///
    /// 責務: 古い世代の失敗で現在の詳細画面KPI表示を上書きしないよう検証した上で失敗状態にします。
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
        state = ConnectionSessionDrivingKPIState(sessionID: expectedSessionID, phase: .failed)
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
