import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceModel` の世代管理・フィルタ再集計・一括ダウンロード・設定更新・ドレインを検証します。
@MainActor
final class AnalysisWorkspaceModelTests: XCTestCase {
    private static let account = "workspace-model-account"
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 車両切替による古い世代結果の決定的な破棄と、共通フィルタ変更時の DB 不要再集計を検証します。
    ///
    /// 責務: `vehicleB` 完了後の `vehicleA` 遅延返却でも状態が汚染されないこと、および 45 日前セッションの期間絞込を確かめます。
    func testGenerationProtectionOnVehicleSwitchAndFilterRecomputeWithoutDBReload() async throws {
        let vehicleA = VehicleProfile(vin: "JF1ZD8MODEL000001", name: "Car A")
        let vehicleB = VehicleProfile(vin: "JF1ZD8MODEL000002", name: "Car B")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicleA, vehicleB]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let sessionA = makeAvailableSession(vehicle: vehicleA, offset: 50)
        let sessionB = makeAvailableSession(vehicle: vehicleB, offset: 100)
        let sessionOldB = makeAvailableSession(vehicle: vehicleB, offset: -45 * 86_400)
        for session in [sessionA, sessionB, sessionOldB] {
            try sessionRepo.save(session)
            rawRepo.entriesBySession[session.id] = [makeLTFTEntry(offset: session.startedAt.timeIntervalSince(baseDate) + 1)]
        }

        let envRepo = makeClearEnvironmentRepo(for: [sessionA.id, sessionB.id, sessionOldB.id])
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo, envRepo: envRepo)
        model.send(.accountIdentifierChanged(Self.account))
        vehicleRepo.holdsLoad = true
        model.send(.vehicleSelected(vehicleA.id))
        await LocationRecordingBoundedWaiter.waitUntil("vehicleA 待機") { vehicleRepo.waitingCount == 1 }
        model.send(.vehicleSelected(vehicleB.id))
        await LocationRecordingBoundedWaiter.waitUntil("vehicleB 待機") { vehicleRepo.waitingCount == 2 }
        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeContinuation(at: 1, with: .success([vehicleA, vehicleB]))
        await LocationRecordingBoundedWaiter.waitUntil("vehicleB 完了待機") { model.state.phase == .loaded }
        XCTAssertEqual(vehicleRepo.waitingCount, 1)
        vehicleRepo.resumeContinuation(at: 0, with: .success([vehicleA, vehicleB]))
        await model.waitUntilIdle()

        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.selectedVehicleID, vehicleB.id)
        XCTAssertEqual(model.state.snapshot?.totalVehicleSessionCount, 2)
        XCTAssertEqual(model.state.snapshot?.filteredSessionCount, 2)
        XCTAssertTrue(model.state.snapshot?.engineCombustion.ltftAirDensity.isWeatherCorrected ?? false)

        let loadCountBeforeFilter = vehicleRepo.loadCallCount
        model.send(.weatherCorrectionToggled(false))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadCountBeforeFilter)
        XCTAssertEqual(model.state.snapshot?.engineCombustion.ltftAirDensity.isWeatherCorrected, false)

        model.send(.weatherFilterChanged(.rainOrWet))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadCountBeforeFilter)
        XCTAssertEqual(model.state.snapshot?.filteredSessionCount, 0)

        model.send(.weatherFilterChanged(.all))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.snapshot?.filteredSessionCount, 2)

        model.send(.periodFilterChanged(.last30Days))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadCountBeforeFilter)
        XCTAssertEqual(model.state.snapshot?.appliedFilter.period, .last30Days)
        XCTAssertEqual(model.state.snapshot?.filteredSessionCount, 1)

        model.send(.periodFilterChanged(.last90Days))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadCountBeforeFilter)
        XCTAssertEqual(model.state.snapshot?.appliedFilter.period, .last90Days)
        XCTAssertEqual(model.state.snapshot?.filteredSessionCount, 2)
    }

    /// 一括ダウンロードの確認アラート見積 → 承認実行 → 部分失敗 → 再集計を検証します。
    func testBatchDownloadConfirmationAndPartialFailure() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8MODEL000003", name: "Car C")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let grdbSessions = try GRDBConnectionSessionRepository(databaseQueue: queue)

        let s1 = try BatchDownloadTestFixture.insertRemovedSession(
            in: grdbSessions, vehicleID: vehicle.id, accountIdentifier: Self.account, startedAt: baseDate.timeIntervalSince1970 + 10, byteCount: 1_000
        )
        let s2 = try BatchDownloadTestFixture.insertRemovedSession(
            in: grdbSessions, vehicleID: vehicle.id, accountIdentifier: Self.account, startedAt: baseDate.timeIntervalSince1970 + 20, byteCount: 2_000
        )
        let t1 = BatchDownloadTestFixture.makeTransfer(for: s1)

        var restoredNotifications = 0
        let batchUseCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: grdbSessions,
            rawLogRepository: grdbSessions,
            transferRepository: BatchRawTransferFake(
                transfers: [s1.id: t1],
                failingSessionIDs: [s2.id: BatchFakeError.network]
            ),
            rawLogRestored: { restoredNotifications += 1 }
        )
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: grdbSessions, rawRepo: grdbSessions, batchDownload: batchUseCase)
        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()

        model.send(.batchDownloadRequested)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.batchDownloadConfirmation?.targetSessionCount, 2)
        XCTAssertEqual(model.state.batchDownloadConfirmation?.totalEstimatedBytes, 3_000)

        model.send(.batchDownloadConfirmationDismissed)
        XCTAssertNil(model.state.batchDownloadConfirmation)
        model.send(.batchDownloadRequested)
        await model.waitUntilIdle()
        model.send(.batchDownloadConfirmed)
        await model.waitUntilIdle()

        XCTAssertEqual(restoredNotifications, 1)
        XCTAssertEqual(model.state.batchDownloadPhase, AnalysisBatchDownloadPhase.completedWithPartialFailure(restoredCount: 1, failedCount: 1))
        XCTAssertEqual(model.state.batchDownloadFailureKey, "analysis.batch_download.error.partial")
        XCTAssertEqual(model.state.pendingDownloadEstimate?.totalCount, 1)

        model.send(.batchDownloadErrorDismissed)
        XCTAssertNil(model.state.batchDownloadFailureKey)
    }

    /// 一括ダウンロード実行中のキャンセルが失敗エラー画面へ遷移せず `.idle` へ戻ることを検証します。
    func testBatchDownloadCancellationDoesNotTriggerFailureState() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8MODEL000005", name: "Car E")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let grdbSessions = try GRDBConnectionSessionRepository(databaseQueue: queue)

        _ = try BatchDownloadTestFixture.insertRemovedSession(
            in: grdbSessions, vehicleID: vehicle.id, accountIdentifier: Self.account, startedAt: baseDate.timeIntervalSince1970 + 10, byteCount: 1_000
        )

        let gate = ConnectionHistoryQueuePauseBox<String, Void>()
        let gatedBatch = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: grdbSessions,
            rawLogRepository: grdbSessions,
            transferRepository: BatchRawTransferFake(
                transfers: [:],
                onDownload: { _ in try await gate.pause(for: "hold") }
            )
        )
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: grdbSessions, rawRepo: grdbSessions, batchDownload: gatedBatch)
        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()
        model.send(.batchDownloadRequested)
        await model.waitUntilIdle()
        model.send(.batchDownloadConfirmed)
        await LocationRecordingBoundedWaiter.waitUntil("DL 停止待機") { gate.isWaiting(for: "hold") }

        model.send(.batchDownloadCancelled)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.batchDownloadPhase, .idle)
        XCTAssertNil(model.state.batchDownloadFailureKey)
    }

    /// 設定更新成功時の即時再解析、保存中二重送信抑止、失敗時非先行更新、およびドレインを検証します。
    ///
    /// 責務: 失敗時非破壊、保存中 `isSavingPreferences` ガード、成功時反映、`cancelAllWork()` + `waitUntilIdle()` を確かめます。
    func testPreferencesUpdateSuccessFailureAndCancelAllWorkDrain() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8MODEL000004", name: "Car D")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let pauseBox = ConnectionHistoryQueuePauseBox<String, Void>()
        let prefsPort = WorkspacePreferencesPortFake(vehicle: vehicle)
        let model = makeModel(vehicleRepo: vehicleRepo, updatePreferences: UpdateVehicleAnalysisPreferencesUseCase(preferencesPort: prefsPort))
        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()

        enum SaveError: Error { case denied }
        prefsPort.error = SaveError.denied
        model.send(.oilThermalProfileUpdated(OilThermalThresholdProfile.preset(for: .heavyDuty)))
        await model.waitUntilIdle()

        XCTAssertNil(model.state.vehicleProfile?.analysisPreferences)
        XCTAssertEqual(model.state.snapshot?.thermalManagement.appliedProfile, .standard)
        XCTAssertEqual(model.state.preferencesFailureKey, "analysis.preferences.error.save_failed")
        model.send(.preferencesErrorDismissed)
        XCTAssertNil(model.state.preferencesFailureKey)

        prefsPort.error = nil
        prefsPort.pauseBox = pauseBox
        let goodOil = OilThermalThresholdProfile.preset(for: .highViscosity)
        model.send(.oilThermalProfileUpdated(goodOil))
        await LocationRecordingBoundedWaiter.waitUntil("保存待機") { pauseBox.isWaiting(for: "save") }
        XCTAssertTrue(model.state.isSavingPreferences)
        model.send(.oilThermalProfileUpdated(OilThermalThresholdProfile.preset(for: .heavyDuty)))
        model.send(.transmissionProfileUpdated(TransmissionAnalysisProfile(mode: .stepped, finalDriveRatio: 4.1, gearRatios: [3.6])))
        XCTAssertEqual(prefsPort.updateCallCount, 2)
        pauseBox.resume(for: "save", returning: ())
        await model.waitUntilIdle()
        XCTAssertFalse(model.state.isSavingPreferences)
        XCTAssertEqual(model.state.vehicleProfile?.analysisPreferences?.oilThermalProfile, goodOil)
        XCTAssertEqual(model.state.snapshot?.thermalManagement.appliedProfile, goodOil)
        XCTAssertNil(model.state.vehicleProfile?.analysisPreferences?.transmissionProfile)

        vehicleRepo.holdsLoad = true
        model.send(.refreshRequested)
        await LocationRecordingBoundedWaiter.waitUntil("refresh 待機") { vehicleRepo.waitingCount == 1 }
        model.cancelAllWork()
        var drained = false
        let drainTask = Task {
            await model.waitUntilIdle()
            drained = true
        }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertFalse(drained, "実行中タスクが残っている間は waitUntilIdle() がブロック待機すべきです")
        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await drainTask.value
        XCTAssertTrue(drained)
        XCTAssertEqual(model.state, AnalysisWorkspaceState())
    }

    /// `vehiclesChanged` によるメモリ再集計・`.idle` 自動ロード・ロード完了前フィルタ変更追従を検証します。
    ///
    /// 責務: サインイン済み `.idle` 状態での自動ロード開始とキャッシュ再集計を確認します。
    func testVehiclesChangedRecomputesFromMemoryAndFilterChangeDuringLoadApplies() async throws {
        var vehicle = VehicleProfile(vin: "JF1ZD8MODEL000014", name: "Car 14")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeAvailableSession(vehicle: vehicle, offset: 100)
        try sessionRepo.save(session)
        rawRepo.entriesBySession[session.id] = [makeLTFTEntry(offset: 101)]
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo, envRepo: makeClearEnvironmentRepo(for: [session.id]))
        model.send(.accountIdentifierChanged(Self.account))

        // `.idle && accountIdentifier != nil` で車両プロフィールが届いた場合に自動ロードを開始する
        model.state.selectedVehicleID = vehicle.id
        model.send(.vehiclesChanged([vehicle]))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.vehicleProfile, vehicle)

        vehicleRepo.holdsLoad = true
        model.send(.refreshRequested)
        await LocationRecordingBoundedWaiter.waitUntil("初回ロード待機") { vehicleRepo.waitingCount == 1 }
        model.send(.weatherCorrectionToggled(false))
        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.snapshot?.engineCombustion.ltftAirDensity.isWeatherCorrected, false)

        let loadCallsBefore = vehicleRepo.loadCallCount
        let newOil = OilThermalThresholdProfile.preset(for: .highViscosity)
        vehicle.analysisPreferences = VehicleAnalysisPreferences(oilThermalProfile: newOil)
        model.send(.vehiclesChanged([vehicle]))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadCallsBefore)
        XCTAssertEqual(model.state.snapshot?.thermalManagement.appliedProfile, newOil)
    }

    /// 同一車両再選択・`dataChanged` 選別・車両一覧変更フォールバック（空一覧含む）・`nil` 選択解除を検証します。
    ///
    /// 責務: 全車両削除による `vehiclesChanged([])` での `.idle` 復帰まで確かめます。
    func testVehicleSelectionDataChangedAndVehiclesFallback() async throws {
        let vehicleA = VehicleProfile(vin: "JF1ZD8MODEL000010", name: "Car 10")
        let vehicleB = VehicleProfile(vin: "JF1ZD8MODEL000011", name: "Car 11")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicleA, vehicleB]
        let model = makeModel(vehicleRepo: vehicleRepo)

        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleSelected(vehicleA.id))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)

        let loadsBase = vehicleRepo.loadCallCount
        model.send(.vehicleSelected(vehicleA.id))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadsBase + 1)

        model.send(.dataChanged(vehicleB.id))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadsBase + 1)

        model.send(.dataChanged(vehicleA.id))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadsBase + 2)

        model.send(.dataChanged(nil))
        await model.waitUntilIdle()
        XCTAssertEqual(vehicleRepo.loadCallCount, loadsBase + 3)

        model.send(.vehiclesChanged([vehicleB]))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.selectedVehicleID, vehicleB.id)

        model.send(.vehiclesChanged([]))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertNil(model.state.selectedVehicleID)
        XCTAssertNil(model.state.vehicleProfile)
        XCTAssertNil(model.state.snapshot)
        XCTAssertTrue(model.state.availableVehicles.isEmpty)

        model.send(.vehicleSelected(vehicleB.id))
        await model.waitUntilIdle()
        model.send(.vehicleSelected(nil))
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertNil(model.state.selectedVehicleID)
    }

    /// トランスミッション設定の更新・失敗バナー・全件一括ダウンロード成功（`.completed`）を検証します。
    func testTransmissionPreferencesAndFullBatchDownloadSuccess() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8MODEL000013", name: "Car 13")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let grdbSessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let s1 = try BatchDownloadTestFixture.insertRemovedSession(
            in: grdbSessions, vehicleID: vehicle.id, accountIdentifier: Self.account, startedAt: baseDate.timeIntervalSince1970 + 10, byteCount: 1_000
        )
        let batchUseCase = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: grdbSessions,
            rawLogRepository: grdbSessions,
            transferRepository: BatchRawTransferFake(transfers: [s1.id: BatchDownloadTestFixture.makeTransfer(for: s1)])
        )
        let prefPort = WorkspacePreferencesPortFake(vehicle: vehicle)
        let model = makeModel(
            vehicleRepo: vehicleRepo,
            sessionRepo: grdbSessions,
            rawRepo: grdbSessions,
            batchDownload: batchUseCase,
            updatePreferences: UpdateVehicleAnalysisPreferencesUseCase(preferencesPort: prefPort)
        )
        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()

        let trans = TransmissionAnalysisProfile(mode: .stepped, finalDriveRatio: 4.1, gearRatios: [3.6, 2.2, 1.5])
        model.send(.transmissionProfileUpdated(trans))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.vehicleProfile?.analysisPreferences?.transmissionProfile, trans)

        enum PrefError: Error { case denied }
        prefPort.error = PrefError.denied
        model.send(.transmissionProfileUpdated(nil))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.preferencesFailureKey, "analysis.preferences.error.save_failed")
        model.send(.preferencesErrorDismissed)
        XCTAssertNil(model.state.preferencesFailureKey)

        XCTAssertTrue(AnalysisBatchDownloadPhase.estimating.isRunning)
        model.send(.batchDownloadRequested)
        await model.waitUntilIdle()
        model.send(.batchDownloadConfirmed)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.batchDownloadPhase, .completed(restoredCount: 1, skippedCount: 0))
    }

    /// 車両不在ロード失敗（初回 `.failed`・更新時 `.loaded` 維持）および `.estimating` キャンセルを検証します。
    func testLoadFailureAndBatchDownloadEstimateCancelTransitions() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8MODEL000012", name: "Car 12")
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let queue = try DatabaseQueue()
        try ProjectZD8DatabaseMigrator.migrator.migrate(queue)
        let grdbSessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        _ = try BatchDownloadTestFixture.insertRemovedSession(
            in: grdbSessions, vehicleID: vehicle.id, accountIdentifier: Self.account, startedAt: baseDate.timeIntervalSince1970 + 10, byteCount: 512
        )
        let gate = ConnectionHistoryQueuePauseBox<String, Void>()
        let gatedBatch = BatchDownloadConnectionSessionRawLogsUseCase(
            sessionRepository: grdbSessions,
            rawLogRepository: grdbSessions,
            transferRepository: BatchRawTransferFake(),
            deletedSessionIDsProvider: { _ in
                try await gate.pause(for: "est")
                return []
            }
        )
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: grdbSessions, rawRepo: grdbSessions, batchDownload: gatedBatch)
        model.send(.accountIdentifierChanged(Self.account))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()

        model.send(.batchDownloadRequested)
        await LocationRecordingBoundedWaiter.waitUntil("見積待機") { gate.isWaiting(for: "est") }
        model.send(.batchDownloadCancelled)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.batchDownloadPhase, .idle)

        vehicleRepo.vehiclesByAccount[Self.account] = []
        model.send(.refreshRequested)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.failureKey, "analysis.workspace.error.load_failed")

        model.send(.vehicleSelected(VehicleID()))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(model.state.failureKey, "analysis.workspace.error.load_failed")
    }

    private func makeLTFTEntry(offset: TimeInterval) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: 1, observedAt: baseDate.addingTimeInterval(offset),
            batchElapsedNanoseconds: 1, service: 0x01, pid: 0x07, payload: [0x88]
        )
    }

    private func makeClearEnvironmentRepo(for sessionIDs: [ConnectionSessionID]) -> AnalysisEnvironmentRepositoryFake {
        let envRepo = AnalysisEnvironmentRepositoryFake()
        let sample = DrivingEnvironmentSample(
            sequence: 0, coordinate: GeoCoordinate(latitude: 35.0, longitude: 139.0)!,
            observedAt: baseDate.addingTimeInterval(101), distanceFromStartMeters: 0,
            temperatureCelsius: 20.0, humidityRatio: 0.5, pressureHectopascals: 1013.0,
            precipitationIntensityMillimetersPerHour: 0.0, windSpeedMetersPerSecond: 1.0,
            windDirectionDegrees: 0.0, conditionCode: "clear", symbolName: "sun.max"
        )
        for sessionID in sessionIDs {
            envRepo.snapshotsBySessionID[sessionID] = DrivingEnvironmentSnapshot(
                sessionID: sessionID, accountIdentifier: Self.account, fetchedAt: baseDate,
                samplingStrategy: .everyFiveKilometers, totalDistanceMeters: 1_000, samples: [sample]
            )!
        }
        return envRepo
    }

    private func makeModel(
        vehicleRepo: AnalysisWorkspaceVehicleRepositoryFake,
        sessionRepo: (any ConnectionSessionRepository)? = nil,
        rawRepo: (any ConnectionSessionRawLogRepository)? = nil,
        envRepo: AnalysisEnvironmentRepositoryFake = AnalysisEnvironmentRepositoryFake(),
        batchDownload: BatchDownloadConnectionSessionRawLogsUseCase? = nil,
        updatePreferences: UpdateVehicleAnalysisPreferencesUseCase? = nil
    ) -> AnalysisWorkspaceModel {
        let resolvedSessionRepo = sessionRepo ?? MutableConnectionSessionRepositoryFake()
        let resolvedRawRepo = rawRepo ?? ScriptedSessionLogRawRepository()
        let definitions = [
            OBDPIDDefinition(
                service: 0x01, pid: 0x07, nameKey: "obd.pid.01.07.name", requiredByteCount: 1,
                formula: "(A-128)*100/128", unit: "%", minimumValue: -100, maximumValue: 99.22, sourceURI: "t://ltft", revision: 1
            )
        ]
        let loadUseCase = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepo, sessionRepository: resolvedSessionRepo, rawLogRepository: resolvedRawRepo,
            definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: definitions),
            capabilityRepository: AnalysisCapabilityRepositoryFake(), environmentRepository: envRepo,
            locationRepository: AnalysisLocationRepositoryFake(), maintenanceReadPort: AnalysisMaintenanceReadPortFake(),
            roadRegulationPort: AnalysisRoadRegulationSummaryPortFake(), now: { [baseDate] in baseDate.addingTimeInterval(200) }
        )
        return AnalysisWorkspaceModel(loadWorkspace: loadUseCase, batchDownload: batchDownload, updatePreferences: updatePreferences)
    }

    private func makeAvailableSession(vehicle: VehicleProfile, offset: TimeInterval) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: Self.account, startedAt: baseDate.addingTimeInterval(offset), vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = baseDate.addingTimeInterval(offset + 30)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1, byteCount: 512, localState: .available, cloudState: .uploaded, manifestDigest: nil, macImportReceipt: nil
        )
        return session
    }
}

@MainActor
private final class WorkspacePreferencesPortFake: AnalysisVehiclePreferencesPort {
    var vehicle: VehicleProfile
    var error: Error?
    var pauseBox: ConnectionHistoryQueuePauseBox<String, Void>?
    private(set) var updateCallCount = 0

    init(vehicle: VehicleProfile, pauseBox: ConnectionHistoryQueuePauseBox<String, Void>? = nil) {
        self.vehicle = vehicle
        self.pauseBox = pauseBox
    }

    func updatePreferences(
        _ preferences: VehicleAnalysisPreferences,
        for vehicleID: VehicleID
    ) async throws -> VehicleProfile {
        updateCallCount += 1
        if let pauseBox { try await pauseBox.pause(for: "save") }
        if let error { throw error }
        vehicle.analysisPreferences = preferences
        vehicle.updatedAt = vehicle.updatedAt.addingTimeInterval(10)
        return vehicle
    }
}
