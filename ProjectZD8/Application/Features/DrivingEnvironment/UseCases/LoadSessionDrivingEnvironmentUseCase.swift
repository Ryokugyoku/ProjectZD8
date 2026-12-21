import Foundation
import ZD8Domain

/// 閲覧時および手動再取得時に走行環境データのインフライト要求を重複排除し、キャンセル境界を分離するユースケースです。
///
/// 同一 `(accountIdentifier, sessionID, kind)` の並行要求では実行中の共有 `Task` を再利用し、
/// 呼び出し側の Task キャンセルでは待機側のみが抜けて共有バックグラウンド処理を道連れにしません。
/// 一方、`cancelWork(for:)` / `cancelAllWork()` 呼び出し時はアカウント切替・削除ドレイン用に共有 `Task` を確実に停止します。
actor LoadSessionDrivingEnvironmentUseCase: SessionEnvironmentWeatherPort {
    /// 実行種別を区別する列挙です。
    enum TaskKind: Hashable, Sendable {
        /// 閲覧専用読込（WeatherKit 非呼出）。
        case loadSaved
        /// 未取得時の 1 回取得・保存（手動取得／再試行）。
        case fetchAndSaveIfMissing
        /// ローカルヒット時の CloudKit 保留再送（WeatherKit 非呼出）。
        case syncPendingRemoteUpload
    }

    /// 共有インフライト処理を一意に識別するキーです。
    struct EnvironmentFetchKey: Hashable, Sendable {
        /// 所有アカウント識別子。
        let accountIdentifier: String
        /// 対象セッション識別子。
        let sessionID: ConnectionSessionID
        /// 処理種別。
        let kind: TaskKind
    }

    /// 呼び出し側の待機継続を安全に 1 回だけ解決するロック付きスロットです。
    final class WaiterSlot: @unchecked Sendable {
        /// 状態保護ロック。
        private let lock = NSLock()
        /// 待機中の継続。
        private var continuation: CheckedContinuation<SessionEnvironmentWeatherResult, Never>?
        /// 確定済みの結果。
        private var finishedResult: SessionEnvironmentWeatherResult?

        /// 継続を接続します。既に結果が確定していれば即座に再開します。
        ///
        /// 責務: 待機登録より先に完了またはキャンセルが到達しても取りこぼしを防ぎます。
        func attach(_ continuation: CheckedContinuation<SessionEnvironmentWeatherResult, Never>) {
            let immediateResult: SessionEnvironmentWeatherResult?
            lock.lock()
            if let finishedResult {
                immediateResult = finishedResult
            } else {
                self.continuation = continuation
                immediateResult = nil
            }
            lock.unlock()
            if let immediateResult {
                continuation.resume(returning: immediateResult)
            }
        }

        /// スロットを結果で確定し、待機中の継続があれば 1 回だけ再開します。
        ///
        /// 責務: 通常完了・呼び出し側キャンセル・強制停止のいずれが先着しても二重 `resume` を防ぎます。
        func finish(with result: SessionEnvironmentWeatherResult) {
            let pendingContinuation: CheckedContinuation<SessionEnvironmentWeatherResult, Never>?
            lock.lock()
            if finishedResult == nil {
                finishedResult = result
                pendingContinuation = continuation
                continuation = nil
            } else {
                pendingContinuation = nil
            }
            lock.unlock()
            pendingContinuation?.resume(returning: result)
        }
    }

    /// 進行中の共有タスクと待機スロット群を保持するエントリです。
    final class InFlightEntry {
        /// 世代を識別する一意な ID。
        let id = UUID()
        /// 非構造化の共有実行タスク。
        var task: Task<Void, Never>?
        /// 結果を待っている呼び出し側スロット一覧。
        var waiters: [WaiterSlot] = []
        /// 結果を待機している外部 UI 呼び出し者の識別子集合です（バッチ合流とは区別します）。
        var externalWaiterIDs: Set<UUID> = []

        /// 指定タスクと全待機スロットを強制停止・解放します。
        ///
        /// 責務: アカウント切替や削除ドレイン時に共有タスクと全待機者を即座に終了させます。
        func cancel() {
            task?.cancel()
            completeWaiters(with: .unavailable(.offlineOrFailed))
        }

        /// 全待機スロットを指定結果で完了させます。
        ///
        /// 責務: 共有タスクの完了結果を相乗りしているすべての呼び出し元へ配布します。
        func completeWaiters(with result: SessionEnvironmentWeatherResult) {
            let targets = waiters
            waiters.removeAll()
            externalWaiterIDs.removeAll()
            for slot in targets {
                slot.finish(with: result)
            }
        }
    }

    /// 実際の取得・永続化を担うユースケースです。
    let fetchUseCase: FetchSessionDrivingEnvironmentUseCase
    /// 現在実行中の共有エントリ辞書です。
    var inFlightEntries: [EnvironmentFetchKey: InFlightEntry] = [:]

    /// 取得ユースケースを注入して初期化します。
    ///
    /// 責務: 閲覧読込と手動再取得の重複排除およびライフサイクル管理の構成を固定します。
    /// - Parameter fetchUseCase: 単一取得および保存済み読込を担うユースケース。
    init(fetchUseCase: FetchSessionDrivingEnvironmentUseCase) {
        self.fetchUseCase = fetchUseCase
    }

    /// アクター破棄時に残存タスクと待機継続を確実に解放します。
    isolated deinit {
        let remaining = Array(inFlightEntries.values)
        inFlightEntries.removeAll()
        for entry in remaining {
            entry.cancel()
        }
    }

    /// 保存済み（GRDB または CloudKit）の走行環境データを重複排除付きで読み込みます（WeatherKit 非呼出）。
    ///
    /// 責務: 閲覧時専用として既取得データの復元を共有タスクで実行し、ローカルヒット時に保留再送があれば非ブロックで起動します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 保存済みスナップショットまたは利用不能理由。
    func loadSaved(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult {
        let key = EnvironmentFetchKey(accountIdentifier: accountIdentifier, sessionID: sessionID, kind: .loadSaved)
        let result = await runShared(key: key) { [fetchUseCase] in
            await fetchUseCase.loadSaved(sessionID: sessionID, accountIdentifier: accountIdentifier)
        }
        if case .available = result,
           !Task.isCancelled,
           fetchUseCase.hasPendingRemoteUpload(sessionID: sessionID, accountIdentifier: accountIdentifier) {
            schedulePendingRemoteSyncIfNeeded(sessionID: sessionID, accountIdentifier: accountIdentifier)
        }
        return result
    }

    /// 未取得の場合に限り環境データを 1 回取得して保存します（重複排除付き・手動取得は設定 OFF を無視）。
    ///
    /// 責務: 同時連打等による重複 WeatherKit コールを防ぎ、共有タスクで 1 回のみ取得・保存を実行します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 取得または保存済みのスナップショット、あるいは利用不能理由。
    func fetchAndSaveIfMissing(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult {
        let key = EnvironmentFetchKey(accountIdentifier: accountIdentifier, sessionID: sessionID, kind: .fetchAndSaveIfMissing)
        return await runShared(key: key) { [fetchUseCase] in
            await fetchUseCase.execute(
                sessionID: sessionID,
                accountIdentifier: accountIdentifier,
                ignoresAutomaticFetchSetting: true
            )
        }
    }

    /// アカウント配下の未同期アップロード分および未取得セッション群を、単一取得と重複排除しつつバッチ処理します。
    ///
    /// 責務: バックグラウンド自動取得と解析画面の手動取得が同一セッションで競合しないよう共有タスクへ合流させます。
    /// - Parameter accountIdentifier: 対象のアカウント識別子。
    /// - Throws: `CancellationError` またはバッチ処理で生じたエラー。
    func fetchPendingBatch(for accountIdentifier: String) async throws {
        try await fetchUseCase.executePending(for: accountIdentifier) { [weak self] sessionID, account in
            guard let self else { throw CancellationError() }
            try await self.processPendingSessionShared(sessionID: sessionID, accountIdentifier: account)
        }
    }

    /// 指定アカウントに対して進行中の共有タスクをすべてキャンセル・管理辞書から除去し、完了まで待機します。
    ///
    /// 責務: サインアウト・アカウント切替・アカウント削除ドレイン時に該当アカウントの処理を停止し、終了完了を待ちます。
    /// - Parameter accountIdentifier: 停止対象のアカウント識別子。
    func cancelWork(for accountIdentifier: String) async {
        let targetKeys = inFlightEntries.keys.filter { $0.accountIdentifier == accountIdentifier }
        var entries: [InFlightEntry] = []
        entries.reserveCapacity(targetKeys.count)
        for key in targetKeys {
            if let entry = inFlightEntries.removeValue(forKey: key) {
                entries.append(entry)
            }
        }
        await drainEntries(entries)
    }

    /// 全アカウントに対して進行中の共有タスクをすべてキャンセル・管理辞書から除去し、完了まで待機します。
    ///
    /// 責務: アカウントスコープの全解除時に全インフライト作業を停止し、終了完了を待ちます。
    func cancelAllWork() async {
        let entries = Array(inFlightEntries.values)
        inFlightEntries.removeAll()
        await drainEntries(entries)
    }

    /// 取り出した共有エントリ群をキャンセルし、すべての実行タスク完了を待ちます。
    ///
    /// 責務: アクター辞書からの除去とキャンセル発行後に各共有 `Task.value` を待機し、再帰デッドロックを防ぎます。
    private func drainEntries(_ entries: [InFlightEntry]) async {
        var tasks: [Task<Void, Never>] = []
        tasks.reserveCapacity(entries.count)
        for entry in entries {
            entry.cancel()
            if let task = entry.task {
                tasks.append(task)
            }
        }
        for task in tasks {
            await task.value
        }
    }

    /// バッチ内の 1 セッションを共有タスク経由で取得し、バッチ契約に応じたエラー／完了を返します。
    ///
    /// 責務: 手動取得と同一の重複排除キーで実行・合流し、キャンセル・スキップ理由・遠隔未同期エラーを切り分けます。
    private func processPendingSessionShared(
        sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) async throws {
        let key = EnvironmentFetchKey(
            accountIdentifier: accountIdentifier,
            sessionID: sessionID,
            kind: .fetchAndSaveIfMissing
        )
        let result = await runShared(key: key) { [fetchUseCase] in
            await fetchUseCase.execute(
                sessionID: sessionID,
                accountIdentifier: accountIdentifier,
                ignoresAutomaticFetchSetting: false
            )
        }
        try Task.checkCancellation()
        switch result {
        case .available:
            if fetchUseCase.hasPendingRemoteUpload(sessionID: sessionID, accountIdentifier: accountIdentifier) {
                throw DrivingEnvironmentError.remoteStoreFailed
            }
        case .unavailable(.noLocationTrack):
            throw DrivingEnvironmentError.insufficientLocationSamples
        case .unavailable(.disabledBySettings):
            throw DrivingEnvironmentError.automaticFetchDisabled
        case .unavailable(.storageUnavailable):
            throw DrivingEnvironmentError.persistenceUnavailable
        case .unavailable(.sessionNotFound):
            throw DrivingEnvironmentError.invalidSession
        case .unavailable(.notFetchedYet), .unavailable(.offlineOrFailed):
            throw DrivingEnvironmentError.weatherFetchFailed
        }
    }

    /// 共有タスクへの登録と呼び出し側キャンセル分離待機を実行します。
    ///
    /// 責務: 共有バックグラウンドタスクを親キャンセルから分離しつつ、呼び出し側キャンセル時は外部待機者登録を外して待機のみ即座に離脱します。
    private func runShared(
        key: EnvironmentFetchKey,
        operation: @escaping @Sendable () async -> SessionEnvironmentWeatherResult
    ) async -> SessionEnvironmentWeatherResult {
        if Task.isCancelled {
            return .unavailable(.offlineOrFailed)
        }
        let slot = WaiterSlot()
        let waiterID = UUID()
        let entryID = registerSlot(slot, waiterID: waiterID, for: key, operation: operation)
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                slot.attach(continuation)
            }
        } onCancel: {
            slot.finish(with: .unavailable(.offlineOrFailed))
            Task { [weak self] in
                await self?.removeExternalWaiter(waiterID, for: key, entryID: entryID)
            }
        }
        removeExternalWaiter(waiterID, for: key, entryID: entryID)
        return result
    }

    /// 既存エントリへの待機登録または新規共有タスクの起動をアクター上で原子的に行います。
    ///
    /// 責務: 外部 UI 待機者 ID を追跡しつつ重複リクエストを同一共有タスクへ合流させ、エントリの世代 ID を返します。
    private func registerSlot(
        _ slot: WaiterSlot,
        waiterID: UUID,
        for key: EnvironmentFetchKey,
        operation: @escaping @Sendable () async -> SessionEnvironmentWeatherResult
    ) -> UUID {
        if let existing = inFlightEntries[key] {
            existing.waiters.append(slot)
            existing.externalWaiterIDs.insert(waiterID)
            return existing.id
        }
        let entry = InFlightEntry()
        entry.waiters.append(slot)
        entry.externalWaiterIDs.insert(waiterID)
        inFlightEntries[key] = entry
        let entryID = entry.id
        entry.task = Task { [weak self] in
            let result = await operation()
            await self?.completeEntry(for: key, entryID: entryID, result: result)
        }
        return entryID
    }

    /// キャンセル離脱または待機完了時に外部 UI 待機者 ID をエントリから除去します。
    ///
    /// 責務: 世代 ID が一致するエントリの待機者集合から離脱済み ID を取り除きます。
    private func removeExternalWaiter(_ waiterID: UUID, for key: EnvironmentFetchKey, entryID: UUID) {
        guard let current = inFlightEntries[key], current.id == entryID else {
            return
        }
        current.externalWaiterIDs.remove(waiterID)
    }

    /// ローカルヒット時の CloudKit 保留再送をアクター管理下のバックグラウンドタスクとして起動します。
    ///
    /// 責務: 同一セッションの重複送信を防ぎ、アカウント切替・削除時にキャンセルおよびドレインできる形で保留再送を登録します。
    private func schedulePendingRemoteSyncIfNeeded(sessionID: ConnectionSessionID, accountIdentifier: String) {
        let key = EnvironmentFetchKey(
            accountIdentifier: accountIdentifier,
            sessionID: sessionID,
            kind: .syncPendingRemoteUpload
        )
        guard inFlightEntries[key] == nil else {
            return
        }
        let entry = InFlightEntry()
        inFlightEntries[key] = entry
        let entryID = entry.id
        entry.task = Task { [weak self, fetchUseCase] in
            await fetchUseCase.syncPendingRemoteSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier)
            await self?.completeEntry(for: key, entryID: entryID, result: .unavailable(.notFetchedYet))
        }
    }

    /// 共有タスクの完了時に世代 ID が一致するエントリだけを辞書から除き、待機者へ結果を返します。
    ///
    /// 責務: キャンセル後に新規登録された後続世代のエントリを誤って削除しないように保護します。
    func completeEntry(
        for key: EnvironmentFetchKey,
        entryID: UUID,
        result: SessionEnvironmentWeatherResult
    ) {
        guard let current = inFlightEntries[key], current.id == entryID else {
            return
        }
        inFlightEntries.removeValue(forKey: key)
        current.completeWaiters(with: result)
    }
}
