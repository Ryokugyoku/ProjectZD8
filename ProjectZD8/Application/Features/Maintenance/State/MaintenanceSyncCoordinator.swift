import Foundation
import ZD8Domain

/// 整備記録のローカル読込・CloudKit 同期タスクの世代管理・編集中保護・保留同期再開を調整します。
@MainActor
final class MaintenanceSyncCoordinator {
    /// ローカル保存・削除・CloudKit 同期の実行補助です。
    private let persistenceFlow: MaintenancePersistenceFlow
    /// 同期完了日時を記録するための時刻取得処理です。
    private let now: @Sendable () -> Date
    /// アカウント世代が有効かつタスクが未キャンセルかを判定します。
    private let isCurrentAccount: @MainActor (String, UInt) -> Bool
    /// 最新のアカウント識別子と世代番号が一致するかを判定します。
    private let matchesAccountGeneration: @MainActor (String, UInt) -> Bool
    /// 最新の整備状態を参照します。
    private let readState: @MainActor () -> MaintenanceState
    /// 整備状態を更新し、必要に応じた副次計算（交換期限再計算等）を反映します。
    private let updateState: @MainActor ((inout MaintenanceState) -> Void) -> Void
    /// 同期タスクの世代番号です。編集開始や同期再起動による古いキャンセル完了時の上書きを防ぎます。
    private var syncGeneration: UInt = 0
    /// 編集中や保存中に届いた同期要求を終了後に実行するための保留フラグです。
    private var pendingRefreshAfterEditing = false
    /// ローカル読込・CloudKit 同期を実行中のタスクです。
    private var syncTask: Task<Void, Never>?

    /// 同期制御に必要な境界と状態アクセス手段を注入します。
    ///
    /// 責務: 非同期の同期処理が直接 `MaintenanceModel` を強参照せずに世代整合性を保って状態を更新できるようにします。
    init(
        persistenceFlow: MaintenancePersistenceFlow,
        now: @escaping @Sendable () -> Date,
        isCurrentAccount: @escaping @MainActor (String, UInt) -> Bool,
        matchesAccountGeneration: @escaping @MainActor (String, UInt) -> Bool,
        readState: @escaping @MainActor () -> MaintenanceState,
        updateState: @escaping @MainActor ((inout MaintenanceState) -> Void) -> Void
    ) {
        self.persistenceFlow = persistenceFlow
        self.now = now
        self.isCurrentAccount = isCurrentAccount
        self.matchesAccountGeneration = matchesAccountGeneration
        self.readState = readState
        self.updateState = updateState
    }

    /// 実行中の同期タスクを破棄します。
    deinit {
        syncTask?.cancel()
    }

    /// アカウント切替・サインアウト時に進行中の同期と保留フラグを破棄します。
    ///
    /// 責務: 前アカウントの保留同期や進行中タスクを新アカウントへ持ち越さないようにします。
    func resetForAccountSwitch() {
        syncGeneration &+= 1
        syncTask?.cancel()
        syncTask = nil
        pendingRefreshAfterEditing = false
    }

    /// 編集開始・記録切替時に進行中の同期タスクを停止し、同期中状態を解除します。
    ///
    /// 責務: 編集中の状態へ非同期同期の完了が割り込まないようにし、中断された同期があれば編集終了後に再実行できるよう保留します。
    func cancelForEditing() {
        let hadActiveSync = syncTask != nil
        syncGeneration &+= 1
        syncTask?.cancel()
        syncTask = nil
        if hadActiveSync {
            pendingRefreshAfterEditing = true
        }
        updateState { $0.isSyncing = false }
    }

    /// アカウント認証直後のローカル読込および遠隔同期を開始します。
    ///
    /// 責務: オフライン表示を先に確保した上で CloudKit 双方向同期へ進みます。
    func startAccountLoadAndSync(account: String, accountGeneration: UInt) {
        syncGeneration &+= 1
        let expectedSyncGeneration = syncGeneration
        updateState {
            $0.isSyncing = true
            $0.phase = .syncing
        }
        syncTask = Task { [weak self] in
            defer { self?.clearSyncTask(for: expectedSyncGeneration) }
            await self?.loadLocalThenSynchronize(
                account: account,
                accountGeneration: accountGeneration,
                expectedSyncGeneration: expectedSyncGeneration
            )
        }
    }

    /// 手動または前面復帰による再同期要求を処理します。
    ///
    /// 責務: 編集中・保存中・確認待ち・同期中の割り込みは保留へ逃がし、実行可能な時のみ既存タスクと直列に同期を起動します。
    func requestRefresh(account: String?, accountGeneration: UInt) {
        let state = readState()
        guard state.draft == nil, state.phase != .saving, state.pendingConfirmation == nil else {
            pendingRefreshAfterEditing = true
            return
        }
        guard let account else { return }
        if state.isSyncing {
            pendingRefreshAfterEditing = true
            return
        }
        enqueueSynchronize(account: account, accountGeneration: accountGeneration)
    }

    /// 編集終了または一覧確認取り下げ時に、保留されていた再同期があれば実行します。
    ///
    /// 責務: `pendingRefreshAfterEditing` が残留しないよう再開可能タイミングで消化します。
    func flushPendingRefreshIfNeeded(account: String?, accountGeneration: UInt) {
        guard pendingRefreshAfterEditing, readState().canStartRefresh else { return }
        pendingRefreshAfterEditing = false
        requestRefresh(account: account, accountGeneration: accountGeneration)
    }

    /// 保存・削除成功後に進行中同期を整理して直列同期を実行し、完了まで待機します。
    ///
    /// 責務: 変更直後の同期が外部の `refreshRequested` と二重実行されないよう `syncTask` 経由で直列化します。
    func runPostMutationSync(account: String, accountGeneration: UInt) async {
        syncGeneration &+= 1
        syncTask?.cancel()
        updateState { $0.isSyncing = false }
        pendingRefreshAfterEditing = false
        enqueueSynchronize(account: account, accountGeneration: accountGeneration)
        await syncTask?.value
    }

    /// 先行同期タスクの終了を待機してから新規同期タスクを起動します。
    ///
    /// 責務: 複数経路から呼ばれても同時に 2 本の `synchronize.execute` が走らないようにします。
    private func enqueueSynchronize(account: String, accountGeneration: UInt) {
        syncGeneration &+= 1
        let expectedSyncGeneration = syncGeneration
        let previousTask = syncTask
        updateState {
            $0.isSyncing = true
            $0.phase = .syncing
        }
        syncTask = Task { [weak self] in
            defer { self?.clearSyncTask(for: expectedSyncGeneration) }
            _ = await previousTask?.value
            await self?.synchronizeRecords(
                account: account,
                accountGeneration: accountGeneration,
                expectedSyncGeneration: expectedSyncGeneration
            )
        }
    }

    /// ローカル読込を実行し、成功時に遠隔同期へ進みます。
    ///
    /// 責務: 初期読込の結果を世代確認付きで反映し、続行可能なら CloudKit 同期を起動します。
    private func loadLocalThenSynchronize(
        account: String,
        accountGeneration: UInt,
        expectedSyncGeneration: UInt
    ) async {
        guard isCurrentAccount(account, accountGeneration), syncGeneration == expectedSyncGeneration else { return }
        let outcome = await persistenceFlow.loadLocalRecords(for: account)
        guard matchesAccountGeneration(account, accountGeneration), syncGeneration == expectedSyncGeneration else {
            return
        }
        guard applyLoadOutcome(outcome) else { return }
        pendingRefreshAfterEditing = false
        await synchronizeRecords(
            account: account,
            accountGeneration: accountGeneration,
            expectedSyncGeneration: expectedSyncGeneration
        )
    }

    /// 初期ローカル読込の結果を状態へ適用し、後続の遠隔同期へ進むかを返します。
    ///
    /// 責務: キャンセル・失敗・成功それぞれの状態更新を分岐し、編集保護を順守します。
    private func applyLoadOutcome(_ outcome: MaintenancePersistenceFlow.LoadOutcome) -> Bool {
        switch outcome {
        case let .loaded(records):
            guard !Task.isCancelled else { return false }
            if readState().canApplySyncOutcome {
                updateState { $0.records = records }
            }
            return true
        case .cancelled:
            clearSyncingOnCancel()
            return false
        case .failed:
            updateState { state in
                state.isSyncing = false
                if state.canApplySyncOutcome {
                    state.phase = .failed
                    state.failureKey = "maintenance.error.load"
                }
            }
            return false
        }
    }

    /// CloudKit 双方向同期を 1 回実行し、結果を編集中保護付きで反映します。
    ///
    /// 責務: 編集中や保存中であれば一覧やエラー表示を壊さず、保留フラグへ切り替えます。
    private func synchronizeRecords(
        account: String,
        accountGeneration: UInt,
        expectedSyncGeneration: UInt
    ) async {
        guard isCurrentAccount(account, accountGeneration), syncGeneration == expectedSyncGeneration else { return }
        guard readState().canApplySyncOutcome else {
            updateState { $0.isSyncing = false }
            pendingRefreshAfterEditing = true
            return
        }
        updateState {
            $0.isSyncing = true
            $0.phase = .syncing
        }
        let outcome = await persistenceFlow.synchronizeRecords(for: account)
        guard matchesAccountGeneration(account, accountGeneration), syncGeneration == expectedSyncGeneration else {
            return
        }
        applySyncOutcome(outcome, account: account, accountGeneration: accountGeneration)
    }

    /// CloudKit 双方向同期の結果を現在状態へ反映します。
    ///
    /// 責務: 成功時は一覧更新と保留同期の消化を行い、失敗時はフォールバック一覧を反映します。
    private func applySyncOutcome(
        _ outcome: MaintenancePersistenceFlow.SyncOutcome,
        account: String,
        accountGeneration: UInt
    ) {
        switch outcome {
        case .cancelled:
            clearSyncingOnCancel()
        case let .synchronized(synchronized):
            applySynchronizedRecords(synchronized, account: account, accountGeneration: accountGeneration)
        case let .failed(fallback):
            applySyncFailure(fallback: fallback)
        }
    }

    /// 同期成功結果を編集中保護確認のうえ状態へ反映し、保留同期があれば再開します。
    ///
    /// 責務: 正常完了後のレコード置換・選択整合・時刻更新・`isSyncing` 解除を行います。
    private func applySynchronizedRecords(
        _ synchronized: [MaintenanceRecord],
        account: String,
        accountGeneration: UInt
    ) {
        guard !Task.isCancelled, readState().canApplySyncOutcome else {
            updateState { $0.isSyncing = false }
            pendingRefreshAfterEditing = true
            return
        }
        updateState { state in
            state.records = synchronized
            if let selected = state.selectedRecordID, !synchronized.contains(where: { $0.id == selected }) {
                state.selectedRecordID = nil
            }
            state.lastSynchronizedAt = now()
            state.isSyncing = false
            state.phase = .idle
            state.failureKey = nil
        }
        flushPendingRefreshIfNeeded(account: account, accountGeneration: accountGeneration)
    }

    /// 同期失敗時にフォールバック一覧と一覧エラーキーを反映します。
    ///
    /// 責務: 編集中状態を壊さずに、非編集時のみ同期エラー表示へ遷移させます。
    private func applySyncFailure(fallback: [MaintenanceRecord]) {
        guard !Task.isCancelled, readState().canApplySyncOutcome else {
            updateState { $0.isSyncing = false }
            pendingRefreshAfterEditing = true
            return
        }
        updateState { state in
            state.records = fallback
            state.isSyncing = false
            state.phase = .failed
            state.failureKey = "maintenance.error.sync"
        }
        pendingRefreshAfterEditing = false
    }

    /// キャンセルされた同期タスクの後始末として同期中フラグと同期フェーズを解除します。
    ///
    /// 責務: 編集状態には一切触れず、非編集中の `.syncing` だけを `.idle` へ戻します。
    private func clearSyncingOnCancel() {
        updateState { state in
            state.isSyncing = false
            if state.draft == nil, state.phase == .syncing {
                state.phase = .idle
            }
        }
    }

    /// 完了した同期タスクが現在世代のままであれば参照を解放します。
    ///
    /// 責務: 完了済みタスクの残留による `cancelForEditing()` の誤判定を防ぎつつ、新しい同期タスクの上書き消去を防止します。
    private func clearSyncTask(for expectedSyncGeneration: UInt) {
        if syncGeneration == expectedSyncGeneration {
            syncTask = nil
        }
    }
}
