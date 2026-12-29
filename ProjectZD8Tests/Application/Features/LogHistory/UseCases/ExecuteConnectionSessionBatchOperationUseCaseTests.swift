import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 一括操作ユースケースの実行・直列化・部分失敗集約・キャンセル・アップロード投入を検証します。
@MainActor
final class ExecuteConnectionSessionBatchOperationUseCaseTests: XCTestCase {
    /// 空配列の実行は副作用なしで0件サマリーを返すことを検証します。
    ///
    /// 責務: 空対象時に進捗コールバックが呼ばれず、空の正常サマリーが返ることを確認します。
    func testExecuteWithEmptySessionsReturnsZeroSummary() async {
        let storage = ExecuteConnectionSessionBatchOperationStorageFake()
        let transfer = ExecuteConnectionSessionBatchOperationTransferFake()
        let useCase = makeUseCase(storage: storage, transfer: transfer)
        var progressEvents: [(Int, Int)] = []

        let summary = await useCase.execute(.delete([])) { completed, total in
            progressEvents.append((completed, total))
        }

        XCTAssertEqual(summary.kind, .delete)
        XCTAssertEqual(summary.totalCount, 0)
        XCTAssertEqual(summary.succeededCount, 0)
        XCTAssertEqual(summary.failedCount, 0)
        XCTAssertFalse(summary.wasCancelled)
        XCTAssertTrue(summary.failureReasons.isEmpty)
        XCTAssertTrue(summary.isFullySucceeded)
        XCTAssertTrue(progressEvents.isEmpty)
    }

    /// 一括削除の全件成功、進捗通知、および削除順序を検証します。
    ///
    /// 責務: 複数セッションの削除が順に実行され、進捗通知と全件成功サマリーが返ることを確認します。
    func testDeleteAllSucceedReportsProgressAndDeletesInOrder() async {
        let s1 = makeSession(endedAt: Date(timeIntervalSince1970: 200))
        let s2 = makeSession(endedAt: Date(timeIntervalSince1970: 300))
        let storage = ExecuteConnectionSessionBatchOperationStorageFake()
        let transfer = ExecuteConnectionSessionBatchOperationTransferFake()
        let useCase = makeUseCase(storage: storage, transfer: transfer)
        var progressEvents: [(Int, Int)] = []

        let summary = await useCase.execute(.delete([s1, s2])) { completed, total in
            progressEvents.append((completed, total))
        }

        XCTAssertEqual(summary.kind, .delete)
        XCTAssertEqual(summary.totalCount, 2)
        XCTAssertEqual(summary.succeededCount, 2)
        XCTAssertEqual(summary.failedCount, 0)
        XCTAssertFalse(summary.hasFailures)
        XCTAssertTrue(summary.isFullySucceeded)
        XCTAssertEqual(transfer.deletedSessionIDs, [s1.id, s2.id])
        XCTAssertEqual(storage.deletedSessionIDs, [s1.id, s2.id])
        XCTAssertEqual(progressEvents.map(\.0), [1, 2])
        XCTAssertEqual(progressEvents.map(\.1), [2, 2])
    }

    /// 一括削除の部分失敗時に途中停止せず完走し、重複排除された失敗理由を返すことを検証します。
    ///
    /// 責務: 各種 `ConnectionSessionRepositoryError` と汎用エラーの理由マッピング・重複排除および部分成功集計を確認します。
    func testDeletePartialFailureContinuesAndDeduplicatesFailureReasons() async {
        let s1 = makeSession()
        let s2 = makeSession()
        let s3 = makeSession()
        let s4 = makeSession()
        let s5 = makeSession()
        let storage = ExecuteConnectionSessionBatchOperationStorageFake()
        let transfer = ExecuteConnectionSessionBatchOperationTransferFake()
        transfer.errorsBySessionID = [
            s1.id: ConnectionSessionRepositoryError.integrityConflict,
            s3.id: ConnectionSessionRepositoryError.remotelyDeleted,
            s4.id: ConnectionSessionRepositoryError.integrityConflict,
            s5.id: BatchTestError.transportFailed
        ]
        let useCase = makeUseCase(storage: storage, transfer: transfer)

        let summary = await useCase.execute(.delete([s1, s2, s3, s4, s5]))

        XCTAssertEqual(summary.totalCount, 5)
        XCTAssertEqual(summary.succeededCount, 1)
        XCTAssertEqual(summary.failedCount, 4)
        XCTAssertEqual(summary.failedSessionIDs, [s1.id, s3.id, s4.id, s5.id])
        XCTAssertTrue(summary.hasFailures)
        XCTAssertFalse(summary.isFullySucceeded)
        XCTAssertEqual(
            summary.failureReasons,
            [
                "history.batch.failure_reason.integrity_conflict",
                "history.batch.failure_reason.remotely_deleted",
                "history.delete.error"
            ]
        )
        XCTAssertEqual(storage.deletedSessionIDs, [s2.id])
    }

    /// 一括容量解放の正常系・部分失敗・依存不在エラーマッピングを検証します。
    ///
    /// 責務: ローカルRaw解放の成功と、`invalidState`・汎用エラー・依存 `nil` の各失敗理由キーを確認します。
    func testReleaseRawCacheSuccessPartialFailureAndUnavailableUseCase() async {
        let safe1 = makeSession(
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "d1"
        )
        let safe2 = makeSession(
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "d2"
        )
        let unavailable = makeSession(localState: .removed, cloudState: .uploaded)
        let storage = ExecuteConnectionSessionBatchOperationStorageFake()
        storage.removeLocalErrorsByID[safe2.id] = BatchTestError.diskIO
        let useCase = makeUseCase(
            storage: storage,
            transfer: ExecuteConnectionSessionBatchOperationTransferFake()
        )

        let summary = await useCase.execute(.releaseRawCache([safe1, safe2, unavailable]))
        XCTAssertEqual(summary.kind, .releaseRawCache)
        XCTAssertEqual(summary.succeededCount, 1)
        XCTAssertEqual(summary.failedCount, 2)
        XCTAssertEqual(summary.failedSessionIDs, [safe2.id, unavailable.id])
        XCTAssertEqual(
            summary.failureReasons,
            ["history.error.local_removal", "history.batch.failure_reason.invalid_state"]
        )
        XCTAssertEqual(storage.removedLocalSessionIDs, [safe1.id])

        let unconfiguredUseCase = ExecuteConnectionSessionBatchOperationUseCase()
        let unconfiguredSummary = await unconfiguredUseCase.execute(.releaseRawCache([safe1]))
        XCTAssertEqual(unconfiguredSummary.failedCount, 1)
        XCTAssertEqual(
            unconfiguredSummary.failureReasons,
            ["history.batch.failure_reason.storage_unavailable"]
        )
    }

    /// 一括停止確認の正常系・全失敗・記録中防御・依存不在を検証します。
    ///
    /// 責務: 中断セッションの停止確認一括実行と、状態不正・保存失敗・依存 `nil` の失敗理由マッピングを確認します。
    func testReviewStopSuccessFailureAndInvalidState() async {
        let reviewable1 = makeSession(endReason: .vehicleNoResponse)
        let reviewable2 = makeSession(endReason: .connectionLost)
        let active = makeSession(endedAt: nil, endReason: nil)
        let storage = ExecuteConnectionSessionBatchOperationStorageFake()
        storage.stopReviewErrorsByID[reviewable2.id] = BatchTestError.saveFailed
        let useCase = makeUseCase(
            storage: storage,
            transfer: ExecuteConnectionSessionBatchOperationTransferFake()
        )

        let partial = await useCase.execute(.reviewStop([reviewable1, reviewable2, active]))
        XCTAssertEqual(partial.kind, .reviewStop)
        XCTAssertEqual(partial.succeededCount, 1)
        XCTAssertEqual(partial.failedCount, 2)
        XCTAssertEqual(partial.failedSessionIDs, [reviewable2.id, active.id])
        XCTAssertEqual(
            partial.failureReasons,
            ["history.stop_review.error", "history.batch.failure_reason.invalid_state"]
        )
        XCTAssertEqual(storage.stopReviewedSessionIDs, [reviewable1.id])

        let allFailed = await useCase.execute(.reviewStop([reviewable2]))
        XCTAssertEqual(allFailed.succeededCount, 0)
        XCTAssertEqual(allFailed.failedCount, 1)
        XCTAssertEqual(ConnectionHistoryBatchResultBanner(summary: allFailed)?.tone, .error)

        let unconfiguredUseCase = ExecuteConnectionSessionBatchOperationUseCase()
        let missingDelete = await unconfiguredUseCase.execute(.delete([reviewable1]))
        let missingReview = await unconfiguredUseCase.execute(.reviewStop([reviewable1]))
        XCTAssertEqual(missingDelete.failureReasons, ["history.batch.failure_reason.storage_unavailable"])
        XCTAssertEqual(missingReview.failureReasons, ["history.batch.failure_reason.storage_unavailable"])
    }

    /// 実行中キャンセルおよび開始前キャンセル時に残件処理を即座に打ち切ることを検証します。
    ///
    /// 責務: `CancellationError` またはタスクキャンセル検出時に残りのセッションへ進まず `wasCancelled == true` となることを確認します。
    func testCancellationStopsRemainingSessions() async {
        let s1 = makeSession()
        let s2 = makeSession()
        let s3 = makeSession()
        let storage = ExecuteConnectionSessionBatchOperationStorageFake()
        let transfer = ExecuteConnectionSessionBatchOperationTransferFake()
        transfer.errorsBySessionID[s2.id] = CancellationError()
        let useCase = makeUseCase(storage: storage, transfer: transfer)

        let midCancelled = await useCase.execute(.delete([s1, s2, s3]))
        XCTAssertTrue(midCancelled.wasCancelled)
        XCTAssertEqual(midCancelled.totalCount, 3)
        XCTAssertEqual(midCancelled.succeededCount, 1)
        XCTAssertEqual(midCancelled.failedCount, 0)
        XCTAssertFalse(midCancelled.isFullySucceeded)
        XCTAssertEqual(transfer.deletedSessionIDs, [s1.id])
        XCTAssertEqual(storage.deletedSessionIDs, [s1.id])

        let preCancelledTask = Task { () -> ConnectionHistoryBatchResultSummary in
            withUnsafeCurrentTask { $0?.cancel() }
            return await useCase.execute(.delete([s1, s2]))
        }
        let preCancelled = await preCancelledTask.value
        XCTAssertTrue(preCancelled.wasCancelled)
        XCTAssertEqual(preCancelled.succeededCount, 0)
        XCTAssertEqual(transfer.deletedSessionIDs, [s1.id])
    }

    /// `enqueueUploads` が送信対象のみを重複なくFIFOキューへ追加することを検証します。
    ///
    /// 責務: 進行中・送信済み・記録中を除外し、軌跡再送対象を含む送信候補だけをキューへ投入することを確認します。
    func testEnqueueUploadsFiltersAndDeduplicatesIntoQueue() {
        let active = makeSession(endedAt: nil, endReason: nil)
        let uploading = makeSession(localState: .available, cloudState: .notUploaded)
        let alreadyQueued = makeSession(localState: .available, cloudState: .failed)
        let newNotUploaded = makeSession(localState: .available, cloudState: .notUploaded)
        let pendingTrack = makeSession(
            localState: .removed,
            cloudState: .uploaded,
            manifestDigest: "d-track"
        )
        let completed = makeSession(
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "d-done"
        )

        var queue = ConnectionHistoryUploadQueue()
        queue.enqueue(alreadyQueued.id, currentlyUploadingID: uploading.id)
        let useCase = ExecuteConnectionSessionBatchOperationUseCase()

        let summary = useCase.enqueueUploads(
            sessions: [active, uploading, alreadyQueued, newNotUploaded, pendingTrack, completed],
            into: &queue,
            currentlyUploadingID: uploading.id,
            pendingLocationTrackSessionIDs: [pendingTrack.id]
        )

        XCTAssertEqual(summary.kind, .upload)
        XCTAssertEqual(summary.totalCount, 4)
        XCTAssertEqual(summary.succeededCount, 2)
        XCTAssertEqual(summary.failedCount, 0)
        XCTAssertFalse(summary.wasCancelled)
        XCTAssertEqual(queue.count, 3)
        XCTAssertEqual(queue.dequeueNext(), alreadyQueued.id)
        XCTAssertEqual(queue.dequeueNext(), newNotUploaded.id)
        XCTAssertEqual(queue.dequeueNext(), pendingTrack.id)
    }

    /// 検証用の一括実行ユースケースを構築します。
    ///
    /// 責務: メモリ上のFakeを使って削除・容量解放・停止確認を結合したテスト対象ユースケースを返します。
    private func makeUseCase(
        storage: ExecuteConnectionSessionBatchOperationStorageFake,
        transfer: ExecuteConnectionSessionBatchOperationTransferFake
    ) -> ExecuteConnectionSessionBatchOperationUseCase {
        ExecuteConnectionSessionBatchOperationUseCase(
            deleteSessionEverywhere: DeleteConnectionSessionEverywhereUseCase(
                localRepository: storage,
                transferRepository: transfer
            ),
            releaseRawCache: ReleaseConnectionSessionRawCacheUseCase(repository: storage),
            reviewInterruptedSession: ReviewInterruptedConnectionSessionUseCase(repository: storage),
            synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator()
        )
    }

    /// 検証用の接続セッションを生成します。
    ///
    /// 責務: 一括処理の各種条件を再現できる接続セッションを返します。
    private func makeSession(
        endedAt: Date? = Date(timeIntervalSince1970: 200),
        endReason: ConnectionSessionEndReason? = .userDisconnected,
        localState: ConnectionSessionLocalRawState = .available,
        cloudState: ConnectionSessionCloudSyncState = .notUploaded,
        manifestDigest: String? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account-1",
            startedAt: Date(timeIntervalSince1970: 100)
        )
        session.endedAt = endedAt
        session.endReason = endReason
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 10,
            byteCount: 1_024,
            localState: localState,
            cloudState: cloudState,
            manifestDigest: manifestDigest,
            macImportReceipt: nil
        )
        return session
    }
}

/// 一括ユースケース検証用のテストエラーです。
private enum BatchTestError: Error {
    case transportFailed
    case diskIO
    case saveFailed
}
