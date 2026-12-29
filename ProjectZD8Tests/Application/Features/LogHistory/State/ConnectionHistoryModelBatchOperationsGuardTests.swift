import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryModel` の一括操作における遅延反映・全失敗・消失セッション除外・単一削除中ガードを検証します。
@MainActor
final class ConnectionHistoryModelBatchOperationsGuardTests: XCTestCase {
    private static let accountA = "account-a"

    /// 実バッチ実行中の先行アップロード失敗完了がループ途中の再読込と次キュー起動を抑止し、完了後に整合することを検証します。
    ///
    /// 責務: `.batchOperationConfirmed` による `.releaseRawCache` 実行中の `deferUploadDuringBatchIfNeeded` 遅延と完了後 1 回再読込を確認します。
    func testPrecedingUploadCompletionDuringBatchIsDeferred() async {
        let s1 = makeSession(offset: 10, duration: 200, cloudState: .notUploaded)
        let s2 = makeSession(offset: 20, duration: 200, cloudState: .uploaded, localState: .available)
        let s3 = makeSession(offset: 30, duration: 200, cloudState: .notUploaded)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, s2, s3])
        let transfer = ConnectionHistoryQueueTransferFake()
        let batchGate = ConnectionHistoryQueuePauseBox<Int, Void>()
        let model = makeModel(storage: storage, transfer: transfer) { try? await batchGate.pause(for: 0) }
        await activateAndSync(model)

        transfer.pauseOnUploadSessionIDs = [s1.id, s3.id]
        model.send(.sessionUploadRequested(s1.id))
        await transfer.waitUntilUploadPaused(for: s1.id)
        model.send(.sessionUploadRequested(s3.id))

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s2.id], anchor: nil))
        model.send(.batchOperationRequested(.releaseRawCache))

        let queryCountBefore = storage.sessionsQueryCount
        model.send(.batchOperationConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("バッチ処理がステップ前で一時停止する") { batchGate.isWaiting(for: 0) }
        XCTAssertTrue(model.state.isBatchOperationRunning)

        transfer.failPausedUpload(for: s1.id, error: NSError(domain: "UploadDeferTest", code: 3))
        await LocationRecordingBoundedWaiter.waitUntil("先行uploadがバッチ実行中に遅延完了する") {
            model.uploadTask == nil && model.state.uploadingSessionID == nil
        }
        XCTAssertTrue(model.state.isBatchOperationRunning)
        XCTAssertEqual(model.state.uploadFailureSessionID, s1.id)
        XCTAssertEqual(storage.sessionsQueryCount, queryCountBefore)
        XCTAssertEqual(transfer.uploadedSessionIDs, [s1.id])

        batchGate.resume(for: 0, returning: ())
        await transfer.waitUntilUploadPaused(for: s3.id)

        XCTAssertFalse(model.state.isBatchOperationRunning)
        XCTAssertEqual(model.state.uploadFailureSessionID, s1.id)
        XCTAssertEqual(model.state.uploadingSessionID, s3.id)
        XCTAssertEqual(storage.sessionsQueryCount, queryCountBefore + 2)
        XCTAssertEqual(model.state.sessions.first(where: { $0.id == s2.id })?.rawLogSummary.localState, .removed)
        XCTAssertEqual(model.state.sessions.first(where: { $0.id == s1.id })?.rawLogSummary.cloudState, .failed)

        transfer.resumePausedUpload(for: s3.id)
        await LocationRecordingBoundedWaiter.waitUntil("待機していたs3のアップロードが完了する") {
            model.state.uploadingSessionID == nil
        }
        XCTAssertEqual(model.state.uploadFailureSessionID, s1.id)
        XCTAssertEqual(transfer.uploadedSessionIDs, [s1.id, s3.id])
    }

    /// 先行 `syncTask` がバッチ実行中に完了した場合、反映を先送りして完了後に追従同期を1回だけ実行することを検証します。
    ///
    /// 責務: `finishSync` 内の `deferSyncIfBatchRunning(reloads:phase:)` と完了後追従同期を確認します。
    func testPrecedingSyncCompletionDuringBatchIsDeferredUntilBatchFinishes() async {
        let s1 = makeSession(offset: 10, duration: 200, cloudState: .uploaded, localState: .available)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1])
        let transfer = ConnectionHistoryQueueTransferFake()
        let batchGate = ConnectionHistoryQueuePauseBox<Int, Void>()
        let model = makeModel(storage: storage, transfer: transfer) { try? await batchGate.pause(for: 0) }
        await activateAndSync(model)

        transfer.pauseOnFetchDeletedSessionIDs = true
        model.send(.refreshRequested)
        await transfer.waitUntilFetchDeletedPaused()
        XCTAssertEqual(model.state.syncPhase, .syncing)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s1.id], anchor: nil))
        model.send(.batchOperationRequested(.releaseRawCache))

        transfer.pauseOnFetchDeletedSessionIDs = false
        let queryCountBefore = storage.sessionsQueryCount
        let fetchDeletedBefore = transfer.fetchDeletedCallCount
        model.send(.batchOperationConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("バッチ処理がステップ前で一時停止する") { batchGate.isWaiting(for: 0) }
        XCTAssertTrue(model.state.isBatchOperationRunning)

        transfer.resumePausedFetchDeleted()
        await LocationRecordingBoundedWaiter.waitUntil("先行syncがバッチ実行中に遅延完了する") { model.syncTask == nil }
        XCTAssertTrue(model.state.isBatchOperationRunning)
        XCTAssertEqual(model.state.syncPhase, .syncing)
        XCTAssertEqual(transfer.fetchDeletedCallCount, fetchDeletedBefore)
        XCTAssertEqual(storage.sessionsQueryCount, queryCountBefore + 3)

        batchGate.resume(for: 0, returning: ())
        await LocationRecordingBoundedWaiter.waitUntil("バッチ完了と追従同期が完了する") {
            !model.state.isBatchOperationRunning && model.state.syncPhase == .synchronized && model.syncTask == nil
        }
        XCTAssertEqual(model.state.batchOperation.resultBanner?.tone, .success)
        XCTAssertEqual(model.state.sessions.first(where: { $0.id == s1.id })?.rawLogSummary.localState, .removed)
        XCTAssertEqual(transfer.fetchDeletedCallCount, fetchDeletedBefore + 1)
        XCTAssertEqual(storage.sessionsQueryCount, queryCountBefore + 9)
    }

    /// `ConnectionHistoryModel` 経由で一括削除が全件失敗した場合に `.error` バナー表示と全失敗セッション選択維持となることを検証します。
    ///
    /// 責務: モデル統合での全件失敗サマリー、`.error` バナー、選択モード維持を確認します。
    func testBatchDeleteAllFailedSetsErrorBannerAndKeepsAllSelection() async {
        let s1 = makeSession(offset: 10, duration: 200)
        let s2 = makeSession(offset: 20, duration: 200)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, s2])
        let transfer = ConnectionHistoryQueueTransferFake()
        transfer.deleteErrorsBySessionID = [
            s1.id: NSError(domain: "AllFailTest", code: 1),
            s2.id: NSError(domain: "AllFailTest", code: 2)
        ]
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s1.id, s2.id], anchor: nil))
        model.send(.batchOperationRequested(.delete))
        model.send(.batchOperationConfirmed)

        await LocationRecordingBoundedWaiter.waitUntil("全件失敗の一括削除が完了する") {
            !model.state.isBatchOperationRunning && model.state.batchOperation.resultSummary != nil
        }

        let summary = model.state.batchOperation.resultSummary
        XCTAssertEqual(summary?.succeededCount, 0)
        XCTAssertEqual(summary?.failedCount, 2)
        XCTAssertEqual(Set(summary?.failedSessionIDs ?? []), [s1.id, s2.id])
        XCTAssertEqual(model.state.batchOperation.resultBanner?.tone, .error)
        XCTAssertTrue(model.state.batchSelection.isSelectionMode)
        XCTAssertEqual(model.state.batchSelection.selectedSessionIDs, [s1.id, s2.id])
        XCTAssertEqual(Set(model.state.sessions.map(\.id)), [s1.id, s2.id])
    }

    /// 部分失敗したセッションIDが一覧再読込時点で既に消滅していた場合に選択集合から除外されることを検証します。
    ///
    /// 責務: `updateSelectionAfterBatchOperation` の `Set(summary.failedSessionIDs).intersection(closedIDs)` 整合を確認します。
    func testBatchPartialFailureExcludesVanishedSessionIDFromSelection() async throws {
        let s1 = makeSession(offset: 10, duration: 200)
        let s2 = makeSession(offset: 20, duration: 200)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, s2])
        let transfer = ConnectionHistoryQueueTransferFake()
        transfer.deleteErrorsBySessionID = [s2.id: NSError(domain: "VanishedTest", code: 4)]
        transfer.pauseOnDeleteSessionIDs = [s1.id]
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s1.id, s2.id], anchor: nil))
        model.send(.batchOperationRequested(.delete))
        model.send(.batchOperationConfirmed)
        await transfer.waitUntilDeletePaused(for: s1.id)

        try storage.deleteSession(s2.id, for: Self.accountA)
        transfer.resumePausedDelete(for: s1.id)

        await LocationRecordingBoundedWaiter.waitUntil("消滅IDを含む一括削除が完了する") {
            !model.state.isBatchOperationRunning && model.state.batchOperation.resultSummary != nil
        }

        XCTAssertEqual(model.state.batchOperation.resultSummary?.succeededCount, 1)
        XCTAssertEqual(model.state.batchOperation.resultSummary?.failedSessionIDs, [s2.id])
        XCTAssertEqual(model.state.batchOperation.resultBanner?.tone, .warning)
        XCTAssertTrue(model.state.sessions.isEmpty)
        XCTAssertTrue(model.state.batchSelection.selectedSessionIDs.isEmpty)
    }

    /// 単一削除実行中（`deletingSessionID != nil`）は一括操作の要求と確定がいずれもガードされることを検証します。
    ///
    /// 責務: `requestBatchOperation` と `confirmBatchOperation` 双方の `state.deletingSessionID == nil` ガードを確認します。
    func testBatchOperationGuardsWhileSingleDeletionRunning() async {
        let s1 = makeSession(offset: 10, duration: 200)
        let s2 = makeSession(offset: 20, duration: 200, endReason: .connectionLost, cloudState: .notUploaded)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, s2])
        let transfer = ConnectionHistoryQueueTransferFake()
        let model = makeModel(storage: storage, transfer: transfer)
        await activateAndSync(model)

        model.send(.batchSelectionEntered)
        model.send(.batchSelectionReplaced([s2.id], anchor: nil))
        model.send(.batchOperationRequested(.delete))
        XCTAssertNotNil(model.state.batchOperation.confirmationPrompt)

        transfer.pauseOnDeleteSessionIDs = [s1.id]
        model.send(.sessionDeletionRequested(s1.id))
        model.send(.sessionDeletionConfirmed)
        await transfer.waitUntilDeletePaused(for: s1.id)
        XCTAssertEqual(model.state.deletingSessionID, s1.id)

        model.send(.batchOperationConfirmed)
        XCTAssertFalse(model.state.isBatchOperationRunning)
        XCTAssertNotNil(model.state.batchOperation.confirmationPrompt)

        model.send(.batchOperationCancelled)
        for kind in [ConnectionHistoryBatchOperationKind.delete, .upload, .releaseRawCache, .reviewStop] {
            model.send(.batchOperationRequested(kind))
            XCTAssertNil(model.state.batchOperation.confirmationPrompt)
            XCTAssertNil(model.state.batchOperation.resultSummary)
        }

        transfer.resumePausedDelete(for: s1.id)
        await LocationRecordingBoundedWaiter.waitUntil("単一削除が完了する") {
            model.state.deletingSessionID == nil
        }
    }

    /// 依存不在・対象0件の各境界条件で一括操作要求が安全にガードされ、状態進捗・バナー色が正しく遷移することを検証します。
    ///
    /// 責務: 依存不在ガード、`runningProgress`・`updateProgress`・全失敗 `.error` バナーを確認します。
    func testBatchGuardsAndOperationStateProgressAndErrorBanner() {
        let s1 = makeSession(offset: 10, duration: 200, cloudState: .notUploaded)
        let active = makeSession(offset: 20, duration: 0, endReason: nil)
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: [s1, active])
        let bareModel = makeModel(
            storage: storage, transfer: ConnectionHistoryQueueTransferFake(),
            includeSync: false, includeDelete: false, includeRaw: false, includeReview: false
        )
        bareModel.send(.accountIdentifierChanged(Self.accountA))
        bareModel.send(.batchSelectionEntered)
        bareModel.send(.batchSelectionReplaced([s1.id, active.id], anchor: nil))

        for kind in [ConnectionHistoryBatchOperationKind.delete, .upload, .releaseRawCache, .reviewStop] {
            bareModel.send(.batchOperationRequested(kind))
            XCTAssertNil(bareModel.state.batchOperation.confirmationPrompt)
            XCTAssertNil(bareModel.state.batchOperation.resultSummary)
        }
        bareModel.send(.batchOperationConfirmed)
        bareModel.send(.batchExecutionCancelled)
        XCTAssertFalse(bareModel.state.isBatchOperationRunning)

        var opState = ConnectionHistoryBatchOperationState()
        XCTAssertNil(opState.runningProgress)
        opState.updateProgress(completedCount: 1, totalCount: 2)
        XCTAssertNil(opState.runningProgress)
        opState.begin(kind: .delete, totalCount: 2)
        opState.updateProgress(completedCount: 2, totalCount: 2)
        XCTAssertEqual(opState.runningProgress?.completedCount, 2)
        opState.finish(with: ConnectionHistoryBatchResultSummary(
            kind: .delete, totalCount: 2, succeededCount: 0, failedCount: 2,
            failedSessionIDs: [s1.id, active.id], wasCancelled: false, failureReasons: ["history.delete.error"]
        ))
        XCTAssertEqual(opState.resultBanner?.tone, .error)
        opState.dismissResult()
        XCTAssertNil(opState.resultBanner)
    }

    /// テスト対象の `ConnectionHistoryModel` を生成します。
    ///
    /// 責務: 必要に応じた依存の有無を切り替えてモデルを組み立てます。
    private func makeModel(
        storage: ConnectionHistoryQueueTestStorageFake, transfer: ConnectionHistoryQueueTransferFake,
        includeSync: Bool = true, includeDelete: Bool = true, includeRaw: Bool = true, includeReview: Bool = true,
        beforeBatchStep: (@Sendable () async -> Void)? = nil
    ) -> ConnectionHistoryModel {
        let sync = includeSync ? SynchronizeConnectionSessionsUseCase(
            sessionRepository: storage, rawLogRepository: storage, sessionErasureRepository: storage,
            transferRepository: transfer, role: .iPhone
        ) : nil
        let deleteEverywhere = includeDelete ? DeleteConnectionSessionEverywhereUseCase(
            localRepository: storage, transferRepository: transfer
        ) : nil
        let releaseRaw = includeRaw ? ReleaseConnectionSessionRawCacheUseCase(repository: storage) : nil
        let reviewInterrupted = includeReview ? ReviewInterruptedConnectionSessionUseCase(repository: storage) : nil
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let batchUseCase = ExecuteConnectionSessionBatchOperationUseCase(
            deleteSessionEverywhere: deleteEverywhere,
            releaseRawCache: releaseRaw,
            reviewInterruptedSession: reviewInterrupted,
            synchronizationCoordinator: coordinator,
            beforeStep: beforeBatchStep
        )
        return ConnectionHistoryModel(
            repository: storage, synchronizeSessions: sync,
            releaseRawCache: releaseRaw,
            deleteSessionEverywhere: deleteEverywhere,
            reviewInterruptedSession: reviewInterrupted,
            synchronizationCoordinator: coordinator,
            executeBatchOperation: batchUseCase
        )
    }

    /// テスト用の接続セッションを生成します。
    ///
    /// 責務: 指定条件を満たすセッションを返します。
    private func makeSession(
        offset: TimeInterval, duration: TimeInterval, endReason: ConnectionSessionEndReason? = .userDisconnected,
        cloudState: ConnectionSessionCloudSyncState = .uploaded, localState: ConnectionSessionLocalRawState = .available
    ) -> ConnectionSession {
        let start = Date(timeIntervalSince1970: 1_000 + offset)
        var session = ConnectionSession(accountIdentifier: Self.accountA, startedAt: start)
        if let endReason {
            session.endedAt = start.addingTimeInterval(duration)
            session.endReason = endReason
        }
        session.startingOdometerKilometers = 100
        session.endingOdometerKilometers = 105
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1, byteCount: 100, localState: localState, cloudState: cloudState,
            manifestDigest: cloudState == .uploaded ? "digest-\(session.id.rawValue.uuidString)" : nil, macImportReceipt: nil
        )
        return session
    }

    /// 指定アカウントを有効化し初回同期完了まで待機します。
    ///
    /// 責務: 非同期テスト開始前の同期済み前提を揃えます。
    private func activateAndSync(_ model: ConnectionHistoryModel) async {
        model.send(.accountIdentifierChanged(Self.accountA))
        await LocationRecordingBoundedWaiter.waitUntil("初回同期完了") { model.state.syncPhase == .synchronized && model.syncTask == nil }
    }
}
