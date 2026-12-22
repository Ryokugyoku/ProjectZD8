import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `BatchDownloadConnectionSessionRawLogsUseCase` の整合性異常系・ロック内状態変化・キャンセル境界・値型クランプを検証します。
@MainActor
final class BatchDownloadConnectionSessionRawLogsUseCaseEdgeCaseTests: XCTestCase {
    /// `sessionID` または `accountIdentifier` が一致しない転送データは `.integrityConflict` で失敗扱いになり、ローカル DB を汚染しないことを検証します。
    ///
    /// 責務: UseCase 内の整合性ガードが他セッション復元や別アカウント混入を防ぎ、`rawLogRestored` を発火しないことを確認します。
    func testExecuteFailsSessionWithIntegrityConflictWithoutPollutingLocalState() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let sessionA = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 300, byteCount: 100)
        let sessionB = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 200, byteCount: 200)
        let unrelated = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: VehicleID(), startedAt: 100, byteCount: 300)
        let otherAccountSession = ConnectionSession(
            id: sessionB.id,
            accountIdentifier: "other-account",
            startedAt: sessionB.startedAt,
            vehicle: sessionB.vehicle
        )
        let cloud = BatchRawTransferFake(transfers: [
            sessionA.id: BatchDownloadTestFixture.makeTransfer(for: unrelated),
            sessionB.id: BatchDownloadTestFixture.makeTransfer(for: otherAccountSession)
        ])
        var restoredNotifications = 0
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            rawLogRestored: { restoredNotifications += 1 }
        )

        let result = try await useCase.execute(for: vehicleID, accountIdentifier: "account")

        XCTAssertTrue(result.restoredSessionIDs.isEmpty)
        XCTAssertEqual(result.failedSessionIDs, [sessionA.id, sessionB.id])
        XCTAssertEqual(result.remainingEstimate.targetSessionIDs, [sessionA.id, sessionB.id])
        XCTAssertEqual(restoredNotifications, 0)
        let persisted = try local.sessions(for: "account").reduce(into: [:]) { $0[$1.id] = $1 }
        XCTAssertEqual(persisted[sessionA.id]?.rawLogSummary.localState, .removed)
        XCTAssertEqual(persisted[sessionB.id]?.rawLogSummary.localState, .removed)
        XCTAssertEqual(persisted[unrelated.id]?.rawLogSummary.localState, .removed)
    }

    /// ロック内再確認時点でローカル削除済みまたは別車両へ変更されたセッションはスキップされ、転送取得が行われないことを検証します。
    ///
    /// 責務: `currentSession == nil` と `vehicle?.id != vehicleID` の `.skipped` 分岐を確認します。
    func testExecuteSkipsSessionsDeletedOrReassignedInsideLock() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let otherVehicleID = VehicleID()
        let first = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 300, byteCount: 100)
        let deletedSession = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 200, byteCount: 200)
        let reassignedSession = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 100, byteCount: 300)
        let cloud = BatchRawTransferFake(
            transfers: [first.id: BatchDownloadTestFixture.makeTransfer(for: first)],
            onDownload: { [local] id in
                guard id == first.id else { return }
                try local.deleteSession(deletedSession.id, for: "account")
                var reassigned = reassignedSession
                reassigned.vehicle = ConnectionSessionVehicle(id: otherVehicleID, name: "GR86", displayIdentifier: "GR86-002")
                try local.save(reassigned)
            }
        )
        var restoredCount = 0
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            rawLogRestored: { restoredCount += 1 }
        )

        let result = try await useCase.execute(for: vehicleID, accountIdentifier: "account")

        XCTAssertEqual(result.restoredSessionIDs, [first.id])
        XCTAssertEqual(result.skippedSessionIDs, [deletedSession.id, reassignedSession.id])
        XCTAssertTrue(result.failedSessionIDs.isEmpty)
        XCTAssertTrue(result.remainingEstimate.isEmpty)
        XCTAssertEqual(cloud.downloadedSessionIDs, [first.id])
        XCTAssertEqual(restoredCount, 1)
    }

    /// 1 件も復元せずにキャンセルした場合は `rawLogRestored` を呼ばず、先行スキップで観測済みの墓石を除外して残見積りを通知することを検証します。
    ///
    /// 責務: `handleCancellation` の未復元時非通知と `lastKnownDeletedIDs` 引き継ぎを確認します。
    func testExecuteCancellationBeforeAnyRestoreDoesNotNotifyAndExcludesSkippedTombstones() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let first = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 200, byteCount: 150)
        let second = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 100, byteCount: 250)
        let gate = ConnectionHistoryQueuePauseBox<ConnectionSessionID, Void>()
        var deletedCalls = 0
        var restoredCount = 0
        var updatedEstimates: [BatchRawDownloadEstimate] = []
        let cloud = BatchRawTransferFake(
            transfers: [second.id: BatchDownloadTestFixture.makeTransfer(for: second)],
            onDownload: { id in
                if id == second.id {
                    try await gate.pause(for: id)
                }
            }
        )
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            deletedSessionIDsProvider: { _ in
                deletedCalls += 1
                // 初回(execute冒頭)は空、2回目(firstロック内)で first を墓石入りにする
                return deletedCalls >= 2 ? [first.id] : []
            },
            rawLogRestored: { restoredCount += 1 }
        )

        let task = Task { @MainActor in
            try await useCase.execute(
                for: vehicleID,
                accountIdentifier: "account",
                remainingEstimateDidUpdate: { updatedEstimates.append($0) }
            )
        }
        await BatchDownloadTestFixture.waitUntil { gate.isWaiting(for: second.id) }
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("キャンセルされたのに成功してしまいました。")
        } catch is CancellationError {
            // 期待通りキャンセル伝播した。
        }
        XCTAssertEqual(restoredCount, 0)
        XCTAssertEqual(updatedEstimates.first?.targetSessionIDs, [first.id, second.id])
        XCTAssertEqual(updatedEstimates.last?.targetSessionIDs, [second.id])
        XCTAssertEqual(updatedEstimates.last?.totalEstimatedBytes, 250)
    }

    /// 完了後再見積り（`finalizeAfterCompletion`）中にキャンセルされても `rawLogRestored` が二重発火しないことを検証します。
    ///
    /// 責務: 復元後の最終 `estimatePendingDownloads` で `CancellationError` が起きた際に通知が 1 回だけ呼ばれることを確認します。
    func testExecuteCancellationDuringFinalEstimateDoesNotDuplicateRawLogRestoredNotification() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let only = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 100, byteCount: 300)
        let cloud = BatchRawTransferFake(transfers: [only.id: BatchDownloadTestFixture.makeTransfer(for: only)])
        var providerCalls = 0
        var restoredCount = 0
        var updatedEstimates: [BatchRawDownloadEstimate] = []
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            deletedSessionIDsProvider: { _ in
                providerCalls += 1
                if providerCalls == 3 {
                    throw CancellationError()
                }
                return []
            },
            rawLogRestored: { restoredCount += 1 }
        )

        do {
            _ = try await useCase.execute(
                for: vehicleID,
                accountIdentifier: "account",
                remainingEstimateDidUpdate: { updatedEstimates.append($0) }
            )
            XCTFail("最終見積りキャンセル時に成功してしまいました。")
        } catch is CancellationError {
            // 期待通りキャンセル伝播した。
        }
        XCTAssertEqual(restoredCount, 1)
        XCTAssertEqual(updatedEstimates.first?.targetSessionIDs, [only.id])
        XCTAssertEqual(updatedEstimates.last, .empty)
    }

    /// 見積り・進捗の値型が範囲外・負の入力を安全な境界へクランプすることを検証します。
    ///
    /// 責務: `BatchRawDownloadEstimate` と `BatchRawDownloadProgress` の境界正規化を確認します。
    func testBatchRawDownloadValueTypesClampOutOfRangeInputs() {
        let estimate = BatchRawDownloadEstimate(targetSessionIDs: [], totalEstimatedBytes: -500)
        XCTAssertEqual(estimate.totalEstimatedBytes, 0)
        XCTAssertEqual(estimate.totalCount, 0)
        XCTAssertTrue(estimate.isEmpty)

        let sessionID = ConnectionSessionID()
        let clampedLowerUpper = BatchRawDownloadProgress(
            totalCount: -1,
            completedCount: -2,
            failedCount: -3,
            currentSessionID: sessionID,
            currentSessionFraction: -0.25,
            overallFraction: 1.75
        )
        XCTAssertEqual(clampedLowerUpper.totalCount, 0)
        XCTAssertEqual(clampedLowerUpper.completedCount, 0)
        XCTAssertEqual(clampedLowerUpper.failedCount, 0)
        XCTAssertEqual(clampedLowerUpper.currentSessionID, sessionID)
        XCTAssertEqual(clampedLowerUpper.currentSessionFraction, 0.0)
        XCTAssertEqual(clampedLowerUpper.overallFraction, 1.0)

        let clampedReversed = BatchRawDownloadProgress(
            totalCount: 2,
            completedCount: 1,
            failedCount: 0,
            currentSessionID: nil,
            currentSessionFraction: 2.5,
            overallFraction: -0.1
        )
        XCTAssertEqual(clampedReversed.currentSessionFraction, 1.0)
        XCTAssertEqual(clampedReversed.overallFraction, 0.0)
    }
}
