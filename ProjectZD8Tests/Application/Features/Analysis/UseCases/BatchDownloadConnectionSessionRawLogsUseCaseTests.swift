import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `BatchDownloadConnectionSessionRawLogsUseCase` の見積り・排他直列化・部分失敗・キャンセル・再集計を検証します。
@MainActor
final class BatchDownloadConnectionSessionRawLogsUseCaseTests: XCTestCase {
    /// 対象車両の `.removed` セッションのみ抽出し、CloudKit 墓石を除外して件数と推定容量を算出することを検証します。
    ///
    /// 責務: 他車両・車両未割当・`.available`/`.empty`・別アカウント・削除墓石が除外され、開始日時降順＋UUID昇順で並ぶことを確認します。
    func testEstimatePendingDownloadsFiltersVehicleStateAndDeletedTombstones() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleA = VehicleID()
        let vehicleB = VehicleID()
        let older = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleA, startedAt: 100, byteCount: 1_024)
        let tiedA = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleA, startedAt: 200, byteCount: 2_048)
        let tiedB = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleA, startedAt: 200, byteCount: 512)
        let deleted = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleA, startedAt: 300, byteCount: 4_096)
        _ = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleB, startedAt: 250, byteCount: 8_192)
        _ = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: nil, startedAt: 255, byteCount: 1_500)
        _ = try BatchDownloadTestFixture.insertRemovedSession(
            in: local,
            vehicleID: vehicleA,
            accountIdentifier: "other-account",
            startedAt: 258,
            byteCount: 2_500
        )
        _ = try BatchDownloadTestFixture.insertAvailableSession(in: local, vehicleID: vehicleA, startedAt: 260)
        _ = try BatchDownloadTestFixture.insertEmptySession(in: local, vehicleID: vehicleA, startedAt: 270)

        let expectedTiedOrder = [tiedA, tiedB]
            .sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
            .map(\.id)
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: BatchRawTransferFake(),
            deletedSessionIDsProvider: { _ in [deleted.id] }
        )

        let estimate = try await useCase.estimatePendingDownloads(for: vehicleA, accountIdentifier: "account")

        XCTAssertEqual(estimate.totalCount, 3)
        XCTAssertEqual(estimate.totalEstimatedBytes, 3_584)
        XCTAssertEqual(estimate.targetSessionIDs, expectedTiedOrder + [older.id])
    }

    /// 墓石取得がオフライン等で失敗時は空集合フォールバックし、キャンセル時は `CancellationError` を伝播することを検証します。
    ///
    /// 責務: `LoadVehicleConditionSummaryUseCase` と同じ削除墓石フォールバックおよびキャンセル伝播方針を確認します。
    func testEstimatePendingDownloadsTombstoneErrorFallbackAndCancellationPropagation() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let target = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 100, byteCount: 512)

        let offlineUseCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: BatchRawTransferFake(),
            deletedSessionIDsProvider: { _ in throw BatchFakeError.network }
        )
        let fallbackEstimate = try await offlineUseCase.estimatePendingDownloads(for: vehicleID, accountIdentifier: "account")
        XCTAssertEqual(fallbackEstimate.targetSessionIDs, [target.id])

        let cancelledUseCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: BatchRawTransferFake(),
            deletedSessionIDsProvider: { _ in throw CancellationError() }
        )
        do {
            _ = try await cancelledUseCase.estimatePendingDownloads(for: vehicleID, accountIdentifier: "account")
            XCTFail("墓石取得キャンセル時に成功してしまいました。")
        } catch is CancellationError {
            // 期待通り伝播した。
        }
    }

    /// 対象 0 件時はロック取得や `rawLogRestored` 通知を行わず空結果と空残見積りを通知することを検証します。
    ///
    /// 責務: ダウンロード不要時に不要なロック・通知・通信が発生せず、残見積りコールバックのみ空で通知されることを確認します。
    func testExecuteReturnsEmptyWhenNoPendingSessionsExist() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        _ = try BatchDownloadTestFixture.insertAvailableSession(in: local, vehicleID: vehicleID, startedAt: 100)
        var lockCallCount = 0
        var restoredCallCount = 0
        var updatedEstimates: [BatchRawDownloadEstimate] = []
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: BatchRawTransferFake(),
            performSynchronized: { operation in
                lockCallCount += 1
                try await operation()
            },
            rawLogRestored: { restoredCallCount += 1 }
        )

        let result = try await useCase.execute(
            for: vehicleID,
            accountIdentifier: "account",
            remainingEstimateDidUpdate: { updatedEstimates.append($0) }
        )

        XCTAssertEqual(result.initialTargetCount, 0)
        XCTAssertTrue(result.restoredSessionIDs.isEmpty)
        XCTAssertTrue(result.remainingEstimate.isEmpty)
        XCTAssertEqual(updatedEstimates, [.empty])
        XCTAssertEqual(lockCallCount, 0)
        XCTAssertEqual(restoredCallCount, 0)
    }

    /// 1 セッション単位の排他実行で順次復元し、進捗モデル・最終閲覧日時・`rawLogRestored`・残見積り更新を正しく通知することを検証します。
    ///
    /// 責務: 全件 1 ロックにせず対象数分の排他実行を行い、正規化進捗・`lastAccessedAt`・開始時/完了時残見積りが記録されることを確認します。
    func testExecuteRestoresSessionsPerLockWithProgressAndNotification() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let first = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 200, byteCount: 1_000)
        let second = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 100, byteCount: 2_000)
        let cloud = BatchRawTransferFake(transfers: [
            first.id: BatchDownloadTestFixture.makeTransfer(for: first),
            second.id: BatchDownloadTestFixture.makeTransfer(for: second)
        ], progressSteps: [0.0, 0.5, 1.0])
        var lockCallCount = 0
        var restoredNotificationCount = 0
        var progresses: [BatchRawDownloadProgress] = []
        var updatedEstimates: [BatchRawDownloadEstimate] = []
        let accessTime = Date(timeIntervalSince1970: 9_999)
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            performSynchronized: { operation in
                lockCallCount += 1
                try await operation()
            },
            rawLogRestored: { restoredNotificationCount += 1 },
            now: { accessTime }
        )

        let result = try await useCase.execute(
            for: vehicleID,
            accountIdentifier: "account",
            progress: { progresses.append($0) },
            remainingEstimateDidUpdate: { updatedEstimates.append($0) }
        )

        XCTAssertEqual(lockCallCount, 2)
        XCTAssertEqual(restoredNotificationCount, 1)
        XCTAssertEqual(result.initialTargetCount, 2)
        XCTAssertEqual(result.initialEstimatedBytes, 3_000)
        XCTAssertEqual(result.restoredSessionIDs, [first.id, second.id])
        XCTAssertTrue(result.failedSessionIDs.isEmpty)
        XCTAssertTrue(result.remainingEstimate.isEmpty)
        XCTAssertEqual(updatedEstimates.count, 2)
        XCTAssertEqual(updatedEstimates.first?.targetSessionIDs, [first.id, second.id])
        XCTAssertEqual(updatedEstimates.first?.totalEstimatedBytes, 3_000)
        XCTAssertEqual(updatedEstimates.last, .empty)
        let stored = try local.sessions(for: "account").reduce(into: [:]) { $0[$1.id] = $1 }
        XCTAssertEqual(stored[first.id]?.rawLogSummary.localState, .available)
        XCTAssertEqual(stored[first.id]?.rawLogSummary.lastAccessedAt, accessTime)
        XCTAssertEqual(stored[second.id]?.rawLogSummary.localState, .available)
        XCTAssertEqual(progresses.last?.overallFraction, 1.0)
        XCTAssertNil(progresses.last?.currentSessionID)
        XCTAssertTrue(progresses.contains { $0.currentSessionID == first.id && $0.currentSessionFraction == 0.5 && $0.overallFraction == 0.25 })
    }

    /// セッション間で `EvictStaleConnectionSessionRawLogsUseCase` 等が割り込んだ場合でも、完了時の残件数・推定容量を最新状態へ再集計します。
    ///
    /// 責務: 1 セッション単位排他がセッション間割り込みを許し、`evictStaleRawLogs` 後の残件数を結果へ反映できることを確認します。
    func testExecuteAllowsInterleavedEvictionBetweenSessionsAndRecalculatesRemainingEstimate() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let first = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 200, byteCount: 100)
        let second = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 100, byteCount: 200)
        let staleUploaded = try BatchDownloadTestFixture.insertAvailableSession(
            in: local,
            vehicleID: vehicleID,
            startedAt: 50,
            byteCount: 777,
            cloudState: .uploaded,
            lastAccessedAt: Date(timeIntervalSince1970: 10)
        )
        let evictUseCase = EvictStaleConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            now: { Date(timeIntervalSince1970: 10 + 4 * 86_400) }
        )
        let gate = ConnectionHistoryQueuePauseBox<ConnectionSessionID, Void>()
        var events: [String] = []
        let cloud = BatchRawTransferFake(
            transfers: [
                first.id: BatchDownloadTestFixture.makeTransfer(for: first),
                second.id: BatchDownloadTestFixture.makeTransfer(for: second)
            ],
            onDownload: { id in
                events.append("download:\(id == first.id ? "1" : "2")")
                if id == first.id {
                    try await gate.pause(for: id)
                }
            }
        )
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            performSynchronized: { try await coordinator.perform($0) },
            now: { Date(timeIntervalSince1970: 10 + 4 * 86_400) }
        )

        let batchTask = Task { @MainActor in
            try await useCase.execute(for: vehicleID, accountIdentifier: "account")
        }
        await BatchDownloadTestFixture.waitUntil { gate.isWaiting(for: first.id) }

        let interleavedTask = Task { @MainActor in
            try await coordinator.perform {
                events.append("evict")
                try evictUseCase.execute(accountIdentifier: "account")
            }
        }
        gate.resume(for: first.id, returning: ())
        try await interleavedTask.value
        let result = try await batchTask.value

        XCTAssertEqual(events, ["download:1", "evict", "download:2"])
        XCTAssertEqual(result.restoredSessionIDs, [first.id, second.id])
        XCTAssertEqual(result.remainingEstimate.totalCount, 1)
        XCTAssertEqual(result.remainingEstimate.targetSessionIDs, [staleUploaded.id])
        XCTAssertEqual(result.remainingEstimate.totalEstimatedBytes, 777)
    }

    /// 実行直前確認で墓石入り・既復元になったセッションはスキップされ、部分失敗時は復元成功分を保持して残りを続行します。
    ///
    /// 責務: ロック内状態再確認によるスキップ、部分失敗の許容、復元成功分の保持と通知を確認します。
    func testExecuteSkipsChangedSessionsAndPreservesPartialSuccessesOnFailure() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let okSession = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 400, byteCount: 100)
        let failSession = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 300, byteCount: 200)
        let skipAvailable = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 200, byteCount: 300)
        let skipTombstone = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 100, byteCount: 400)
        var dynamicDeleted: Set<ConnectionSessionID> = []
        var restoredNotifications = 0
        let cloud = BatchRawTransferFake(
            transfers: [okSession.id: BatchDownloadTestFixture.makeTransfer(for: okSession)],
            failingSessionIDs: [failSession.id: BatchFakeError.network],
            onDownload: { [local] id in
                if id == okSession.id {
                    try local.restoreVerifiedTransfer(BatchDownloadTestFixture.makeTransfer(for: skipAvailable))
                    dynamicDeleted.insert(skipTombstone.id)
                }
            }
        )
        let useCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            deletedSessionIDsProvider: { _ in dynamicDeleted },
            rawLogRestored: { restoredNotifications += 1 }
        )

        let result = try await useCase.execute(for: vehicleID, accountIdentifier: "account")

        XCTAssertEqual(result.restoredSessionIDs, [okSession.id])
        XCTAssertEqual(result.failedSessionIDs, [failSession.id])
        XCTAssertEqual(result.skippedSessionIDs, [skipAvailable.id, skipTombstone.id])
        XCTAssertEqual(result.restoredCount, 1)
        XCTAssertEqual(result.failedCount, 1)
        XCTAssertEqual(result.skippedCount, 2)
        XCTAssertEqual(result.remainingEstimate.targetSessionIDs, [failSession.id])
        XCTAssertEqual(restoredNotifications, 1)
        XCTAssertFalse(cloud.downloadedSessionIDs.contains(skipAvailable.id))
        XCTAssertFalse(cloud.downloadedSessionIDs.contains(skipTombstone.id))
    }

    /// 実行中のタスクキャンセルは失敗エラーにせず即座に `CancellationError` を伝播し、復元済み通知と最新ローカル残見積りを更新します。
    ///
    /// 責務: 1 件目復元後の 2 件目キャンセル時に復元分を保持しつつキャンセル伝播・残件数再計算を行うことを確認します。
    func testExecutePropagatesCancellationAndUpdatesRemainingLocalEstimate() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let vehicleID = VehicleID()
        let first = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 200, byteCount: 150)
        let second = try BatchDownloadTestFixture.insertRemovedSession(in: local, vehicleID: vehicleID, startedAt: 100, byteCount: 250)
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let gate = ConnectionHistoryQueuePauseBox<ConnectionSessionID, Void>()
        var restoredCount = 0
        var updatedEstimates: [BatchRawDownloadEstimate] = []
        let cloud = BatchRawTransferFake(
            transfers: [
                first.id: BatchDownloadTestFixture.makeTransfer(for: first),
                second.id: BatchDownloadTestFixture.makeTransfer(for: second)
            ],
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
            performSynchronized: { try await coordinator.perform($0) },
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
        XCTAssertEqual(restoredCount, 1)
        XCTAssertEqual(updatedEstimates.first?.totalCount, 2)
        XCTAssertEqual(updatedEstimates.last?.totalCount, 1)
        XCTAssertEqual(updatedEstimates.last?.totalEstimatedBytes, 250)
        XCTAssertEqual(updatedEstimates.last?.targetSessionIDs, [second.id])
    }
}
