import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceModel+BatchDownload` の完了直前キャンセル競合および見積り/実行致命的失敗を検証します。
@MainActor
final class AnalysisWorkspaceModelBatchDownloadTests: XCTestCase {
    private static let account = "workspace-batch-account"
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// `batchDownload.execute` 完了直前（`CancellationError` 非送出かつ `Task.isCancelled == true`）のキャンセル競合で
    /// `batchDownloadPhase` が `.downloading` に固着せず `.idle` へ復帰し、再実行できることを検証します。
    ///
    /// 責務: `AnalysisWorkspaceModel+BatchDownload.runBatchDownload` のキャンセル競合回帰防止を確認します。
    func testBatchDownloadCancellationNearCompletionResetsDownloadingPhaseToIdle() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8BATCH000001", name: "Batch Race")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let grdbSessions = try GRDBConnectionSessionRepository(databaseQueue: queue)

        let session = try BatchDownloadTestFixture.insertRemovedSession(
            in: grdbSessions,
            vehicleID: vehicle.id,
            accountIdentifier: Self.account,
            startedAt: baseDate.timeIntervalSince1970 + 10,
            byteCount: 1_024
        )

        var deletedCallCount = 0
        let finalizeGate = ConnectionHistoryQueuePauseBox<String, Void>()
        let batchUseCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: grdbSessions,
            rawLogRepository: grdbSessions,
            transferRepository: BatchRawTransferFake(transfers: [session.id: BatchDownloadTestFixture.makeTransfer(for: session)]),
            deletedSessionIDsProvider: { _ in
                deletedCallCount += 1
                // 3 回目（execute 内の finalizeAfterCompletion -> estimatePendingDownloads）でゲート停止し、
                // キャンセル後に CancellationError を投げず正常リターンして Task.isCancelled == true 競合を再現する
                if deletedCallCount == 3 {
                    try? await finalizeGate.pause(for: "finalize")
                }
                return []
            }
        )
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: grdbSessions, rawRepo: grdbSessions, batchDownload: batchUseCase)
        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()

        model.send(.batchDownloadRequested)
        await model.waitUntilIdle()
        model.send(.batchDownloadConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("完了直前ゲート停止待機") { finalizeGate.isWaiting(for: "finalize") }

        model.send(.batchDownloadCancelled)
        finalizeGate.resume(for: "finalize", returning: ())
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.batchDownloadPhase, .idle)
        XCTAssertFalse(model.state.batchDownloadPhase.isRunning)
        XCTAssertNil(model.state.batchDownloadFailureKey)

        // 固着していなければ再度の見積り要求を受け付けられる
        model.send(.batchDownloadRequested)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.batchDownloadPhase, .idle)
    }

    /// 一括ダウンロードの見積り失敗時および実行時の致命的失敗時に適切なフェーズとエラーキーが設定されることを検証します。
    ///
    /// 責務: `analysis.batch_download.error.estimate` と `.failed` / `analysis.batch_download.error.failed` の遷移を確認します。
    func testBatchDownloadEstimateFailureAndFatalExecutionFailure() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8BATCH000002", name: "Batch Failure")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]

        let sessionRepo = FailableBatchSessionRepositoryFake()
        var removed = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: baseDate.addingTimeInterval(10),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        removed.endedAt = baseDate.addingTimeInterval(40)
        removed.endReason = .userDisconnected
        removed.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 1_024,
            localState: .removed,
            cloudState: .uploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        try sessionRepo.save(removed)

        let rawRepo = ScriptedSessionLogRawRepository()
        let batchUseCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: sessionRepo,
            rawLogRepository: rawRepo,
            transferRepository: BatchRawTransferFake(),
            deletedSessionIDsProvider: { _ in [] }
        )
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo, batchDownload: batchUseCase)
        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()

        // 1. 見積り失敗
        sessionRepo.sessionsError = FailableBatchSessionRepositoryFake.StubError.readFailed
        model.send(.batchDownloadRequested)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.batchDownloadPhase, .idle)
        XCTAssertEqual(model.state.batchDownloadFailureKey, "analysis.batch_download.error.estimate")

        // 2. 見積り成功後に致命的失敗（execute 内で sessionRepository.sessions がエラー送出）
        sessionRepo.sessionsError = nil
        model.send(.batchDownloadRequested)
        await model.waitUntilIdle()
        XCTAssertNotNil(model.state.batchDownloadConfirmation)

        sessionRepo.sessionsError = FailableBatchSessionRepositoryFake.StubError.readFailed
        model.send(.batchDownloadConfirmed)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.batchDownloadPhase, .failed)
        XCTAssertEqual(model.state.batchDownloadFailureKey, "analysis.batch_download.error.failed")
    }

    private func makeModel(
        vehicleRepo: AnalysisWorkspaceVehicleRepositoryFake,
        sessionRepo: any ConnectionSessionRepository,
        rawRepo: any ConnectionSessionRawLogRepository,
        batchDownload: BatchDownloadConnectionSessionRawLogsUseCase
    ) -> AnalysisWorkspaceModel {
        let loadUseCase = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepo,
            sessionRepository: sessionRepo,
            rawLogRepository: rawRepo,
            definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: []),
            capabilityRepository: AnalysisCapabilityRepositoryFake(),
            environmentRepository: AnalysisEnvironmentRepositoryFake(),
            locationRepository: AnalysisLocationRepositoryFake(),
            maintenanceReadPort: AnalysisMaintenanceReadPortFake(),
            roadRegulationPort: AnalysisRoadRegulationSummaryPortFake(),
            deletedSessionIDsProvider: { _ in [] },
            now: { [baseDate] in baseDate.addingTimeInterval(200) }
        )
        return AnalysisWorkspaceModel(
            loadWorkspace: loadUseCase,
            batchDownload: batchDownload
        )
    }
}

private final class FailableBatchSessionRepositoryFake: ConnectionSessionRepository {
    enum StubError: Error { case readFailed }

    private var stored: [ConnectionSession] = []
    var sessionsError: Error?

    func save(_ session: ConnectionSession) throws {
        if let index = stored.firstIndex(where: { $0.id == session.id }) {
            stored[index] = session
        } else {
            stored.append(session)
        }
    }

    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        if let sessionsError { throw sessionsError }
        return stored.filter { $0.accountIdentifier == accountIdentifier }
    }
}
