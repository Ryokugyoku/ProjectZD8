import Foundation
import ZD8Domain

extension LoadSessionDrivingEnvironmentUseCase {
    /// 遠隔ストア上の既取得スナップショットとローカル保留分を双方向同期します（WeatherKit 非呼出）。
    ///
    /// 責務: `loadSaved` と同一の `.loadSaved` キーで重複排除しつつ、CloudKit 間の双方向補完を実行します。
    /// - Parameter accountIdentifier: 同期対象の Apple アカウント識別子。
    /// - Returns: 新規保存された件数と、部分失敗時の最初の非キャンセルエラー。
    /// - Throws: `CancellationError`、一覧照会エラー、または永続化エラー。
    func synchronizeCloudSnapshots(
        for accountIdentifier: String
    ) async throws -> (downloadedCount: Int, firstError: (any Error)?) {
        try await fetchUseCase.synchronizeCloudSnapshots(for: accountIdentifier) { [weak self] sessionID, account in
            guard let self else { throw CancellationError() }
            return try await self.runBatchRestore(sessionID: sessionID, accountIdentifier: account)
        }
    }

    /// バッチ同期から 1 セッションのクラウド復元を `.loadSaved` キーへ合流させて実行します。
    ///
    /// 責務: 外部 UI 待機者とは区別して合流し、バッチキャンセル時はバッチ専用タスクを確実に停止・ドレインしてから離脱します。
    /// - Parameters:
    ///   - sessionID: 復元対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 復元されたスナップショット。未存在なら `nil`。
    /// - Throws: `CancellationError` または復元ドメインエラー。
    private func runBatchRestore(
        sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) async throws -> DrivingEnvironmentSnapshot? {
        try Task.checkCancellation()
        let key = EnvironmentFetchKey(accountIdentifier: accountIdentifier, sessionID: sessionID, kind: .loadSaved)
        let slot = WaiterSlot()
        let entryID = registerBatchSlot(slot, for: key) { [fetchUseCase] in
            await fetchUseCase.restoreRemoteIfMissing(sessionID: sessionID, accountIdentifier: accountIdentifier)
        }
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                slot.attach(continuation)
            }
        } onCancel: {
            slot.finish(with: .unavailable(.offlineOrFailed))
        }
        if Task.isCancelled {
            await cancelAndDrainIfBatchOnly(key: key, entryID: entryID)
            throw CancellationError()
        }
        return try mapBatchRestoreResult(result)
    }

    /// バッチ専用の待機スロットを既存エントリまたは新規 `.loadSaved` エントリへ登録します。
    ///
    /// 責務: `externalWaiterIDs` を増やさずに共有タスクへ合流し、エントリの世代 ID を返します。
    private func registerBatchSlot(
        _ slot: WaiterSlot,
        for key: EnvironmentFetchKey,
        operation: @escaping @Sendable () async -> SessionEnvironmentWeatherResult
    ) -> UUID {
        if let existing = inFlightEntries[key] {
            existing.waiters.append(slot)
            return existing.id
        }
        let entry = InFlightEntry()
        entry.waiters.append(slot)
        inFlightEntries[key] = entry
        let entryID = entry.id
        entry.task = Task { [weak self] in
            let result = await operation()
            await self?.completeEntry(for: key, entryID: entryID, result: result)
        }
        return entryID
    }

    /// バッチキャンセル時に外部 UI 待機者が存在しない場合のみ共有タスクを停止し、終了完了まで待機します。
    ///
    /// 責務: UI 待機者を道連れにせず、バッチ専用タスクの完了後に `synchronizationCoordinator.perform` を抜けられるようにします。
    private func cancelAndDrainIfBatchOnly(key: EnvironmentFetchKey, entryID: UUID) async {
        guard let current = inFlightEntries[key],
              current.id == entryID,
              current.externalWaiterIDs.isEmpty else {
            return
        }
        inFlightEntries.removeValue(forKey: key)
        current.cancel()
        if let task = current.task {
            await task.value
        }
    }

    /// 共有復元タスクの `SessionEnvironmentWeatherResult` をバッチ戻り値およびエラーへ変換します。
    ///
    /// 責務: 利用可能・未取得・各種失敗を `synchronizeCloudSnapshots` が期待する結果・エラーへ写像します。
    private func mapBatchRestoreResult(_ result: SessionEnvironmentWeatherResult) throws -> DrivingEnvironmentSnapshot? {
        switch result {
        case let .available(snapshot):
            return snapshot
        case .unavailable(.notFetchedYet):
            return nil
        case .unavailable(.sessionNotFound):
            throw DrivingEnvironmentError.invalidSession
        case .unavailable(.storageUnavailable):
            throw DrivingEnvironmentError.persistenceUnavailable
        case .unavailable(.noLocationTrack):
            throw DrivingEnvironmentError.insufficientLocationSamples
        case .unavailable(.disabledBySettings):
            throw DrivingEnvironmentError.automaticFetchDisabled
        case .unavailable(.offlineOrFailed):
            throw DrivingEnvironmentError.remoteStoreFailed
        }
    }
}
