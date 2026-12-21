import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleConditionSummaryModel` の状態遷移・キャッシュ制御・三重世代競合・AI 要約 PII 遮断を検証します。
@MainActor
final class VehicleConditionSummaryModelTests: XCTestCase {
    /// アカウント未設定時の操作拒否・空文字正規化・同値維持・切替時の完全初期化を検証します。
    ///
    /// 責務: `accountIdentifier == nil` で読込と AI 生成が起動せず、アカウント変更時に状態とキャッシュが破棄されることを確認します。
    func testAccountGuardsIgnoreActionsWithoutAccountAndResetOnAccountSwitch() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST0000001", name: "MyBRZ")
        let vehicleRepo = ConditionModelVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount = ["account-a": [vehicle]]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(vehicle: vehicle, offset: 10)
        try sessionRepo.save(session)
        rawRepo.entriesBySession[session.id] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: Date(timeIntervalSince1970: 1_010),
                batchElapsedNanoseconds: 1, service: 0x01, pid: 0x0C, payload: [0x0F, 0xA0]
            )
        ]
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo)

        model.send(.vehicleSelected(vehicle.id))
        model.send(.refreshRequested)
        model.send(.narrativeRequested)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state, VehicleConditionSummaryState())
        XCTAssertEqual(vehicleRepo.loadCallCount, 0)

        model.send(.accountIdentifierChanged("account-a"))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)

        model.send(.accountIdentifierChanged("account-a"))
        XCTAssertEqual(model.state.phase, .loaded)

        model.send(.accountIdentifierChanged(""))
        XCTAssertNil(model.accountIdentifier)
        XCTAssertEqual(model.state, VehicleConditionSummaryState())

        model.send(.accountIdentifierChanged("account-a"))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()
        model.send(.accountIdentifierChanged("account-b"))
        XCTAssertEqual(model.state, VehicleConditionSummaryState())
    }

    /// `.vehicleSelected` による `.loading` → `.loaded` / `.failed` 遷移を検証します。
    ///
    /// 責務: 正常読込・車両不在エラー・保存先読込エラー時の状態と `failureKey` を確認します。
    func testVehicleSelectedTransitionsToLoadedAndFailedStates() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST0000002", name: "TrackCar")
        let vehicleRepo = ConditionModelVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount = ["account-a": [vehicle]]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(vehicle: vehicle, offset: 20)
        try sessionRepo.save(session)
        rawRepo.entriesBySession[session.id] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: Date(timeIntervalSince1970: 1_020),
                batchElapsedNanoseconds: 1, service: 0x01, pid: 0x0C, payload: [0x0F, 0xA0]
            )
        ]

        vehicleRepo.holdsLoad = true
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo)
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.vehicleSelected(vehicle.id))
        XCTAssertEqual(model.state.phase, .loading)
        XCTAssertEqual(model.state.selectedVehicleID, vehicle.id)
        await LocationRecordingBoundedWaiter.waitUntil("load waiting") { vehicleRepo.waitingCount == 1 }

        model.send(.vehicleSelected(vehicle.id))
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(vehicleRepo.loadCallCount, 1)

        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.profile?.analyzedSessionCount, 1)
        XCTAssertNil(model.state.failureKey)
        XCTAssertFalse(model.state.isRefreshing)

        // .loaded 状態の同一車両を再選択すると isRefreshing == true 経路で再読込する
        vehicleRepo.holdsLoad = true
        model.send(.vehicleSelected(vehicle.id))
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertTrue(model.state.isRefreshing)
        await LocationRecordingBoundedWaiter.waitUntil("reselect refresh") { vehicleRepo.waitingCount == 1 }
        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertFalse(model.state.isRefreshing)

        model.send(.vehicleSelected(VehicleID()))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(model.state.failureKey, "analysis.condition.error.vehicle_not_found")

        model.send(.accountIdentifierChanged("account-b"))
        model.send(.accountIdentifierChanged("account-a"))
        rawRepo.onEntriesFetch = { _, _ in throw ConnectionSessionRepositoryError.unavailable }
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.phase, .failed)
        XCTAssertEqual(model.state.failureKey, "analysis.condition.error.storage")
    }

    /// 環境フィルタ切替時のキャッシュ再集計（Raw I/O なし）と `.refreshRequested` の更新を検証します。
    ///
    /// 責務: フィルタ切替で Raw 再読込が走らず即時集計され、リフレッシュ要求では最新取得が走ることを確認します。
    func testEnvironmentFilterChangedRebuildsFromCacheWithoutRawIOAndTracksRefresh() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST0000003", name: "Daily")
        let vehicleRepo = ConditionModelVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount = ["account-a": [vehicle]]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let envRepo = DrivingEnvironmentSnapshotRepositoryFake()

        let drySession = makeSession(vehicle: vehicle, offset: 30)
        try sessionRepo.save(drySession)
        rawRepo.entriesBySession[drySession.id] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: Date(timeIntervalSince1970: 1_031),
                batchElapsedNanoseconds: 1, service: 0x01, pid: 0x0C, payload: [0x0F, 0xA0]
            )
        ]
        envRepo.seed(try makeDrySnapshot(sessionID: drySession.id), isPendingRemoteUpload: false)

        var rawFetchCount = 0
        rawRepo.onEntriesFetch = { _, after in if after == nil { rawFetchCount += 1 } }
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo, envRepo: envRepo)
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()
        XCTAssertEqual(rawFetchCount, 1)

        model.send(.environmentFilterChanged(.rainOrStrongWind))
        await model.waitUntilIdle()
        XCTAssertEqual(rawFetchCount, 1)
        XCTAssertEqual(model.state.profile?.appliedFilter, .rainOrStrongWind)
        XCTAssertEqual(model.state.profile?.analyzedSessionCount, 0)

        model.send(.environmentFilterChanged(.dryAndCalm))
        await model.waitUntilIdle()
        XCTAssertEqual(rawFetchCount, 1)
        XCTAssertEqual(model.state.profile?.analyzedSessionCount, 1)

        vehicleRepo.holdsLoad = true
        model.send(.refreshRequested)
        XCTAssertTrue(model.state.isRefreshing)
        await LocationRecordingBoundedWaiter.waitUntil("refresh load") { vehicleRepo.waitingCount == 1 }
        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await model.waitUntilIdle()
        XCTAssertFalse(model.state.isRefreshing)
        XCTAssertEqual(model.state.profile?.analyzedSessionCount, 1)
    }

    /// `.dataChanged` によるキャッシュ無効化と対象車両一致時のみの再読込を検証します。
    ///
    /// 責務: 他車両通知では再読込せず、選択中車両または `nil` 通知時はキャッシュ破棄と再取得が走ることを確認します。
    func testDataChangedInvalidatesCacheAndReloadsOnlyWhenMatching() async throws {
        let vehicleA = VehicleProfile(vin: "JF1ZD8TEST0000010", name: "CarA")
        let vehicleB = VehicleProfile(vin: "JF1ZD8TEST0000011", name: "CarB")
        let vehicleRepo = ConditionModelVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount = ["account-a": [vehicleA, vehicleB]]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let sessionA = makeSession(vehicle: vehicleA, offset: 10)
        try sessionRepo.save(sessionA)
        rawRepo.entriesBySession[sessionA.id] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: Date(timeIntervalSince1970: 1_011),
                batchElapsedNanoseconds: 1, service: 0x01, pid: 0x0C, payload: [0x0F, 0xA0]
            )
        ]

        var rawFetchCount = 0
        rawRepo.onEntriesFetch = { _, after in if after == nil { rawFetchCount += 1 } }
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo)
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.vehicleSelected(vehicleA.id))
        await model.waitUntilIdle()
        XCTAssertEqual(rawFetchCount, 1)

        model.send(.dataChanged(vehicleB.id))
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(rawFetchCount, 1)

        model.send(.dataChanged(vehicleA.id))
        await model.waitUntilIdle()
        XCTAssertEqual(rawFetchCount, 2)

        model.send(.dataChanged(nil))
        await model.waitUntilIdle()
        XCTAssertEqual(rawFetchCount, 3)
    }

    /// 車両切替・アカウント切替・フィルタ追従を含む三重世代競合で古い応答が破棄されることを検証します。
    ///
    /// 責務: 先行タスクの遅延成功・遅延失敗が後続車両・後続アカウントの状態を上書きしないことを確認します。
    func testTripleGenerationConflictDiscardsStaleVehicleAndAccountResponses() async throws {
        let vehicleA = VehicleProfile(vin: "JF1ZD8TEST0000020", name: "CarA")
        let vehicleB = VehicleProfile(vin: "JF1ZD8TEST0000021", name: "CarB")
        let vehicleRepo = ConditionModelVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount = ["account-a": [vehicleA, vehicleB], "account-b": [vehicleB]]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        try sessionRepo.save(makeSession(vehicle: vehicleA, offset: 10))
        try sessionRepo.save(makeSession(vehicle: vehicleB, offset: 20))

        vehicleRepo.holdsLoad = true
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo)
        model.send(.accountIdentifierChanged("account-a"))

        model.send(.vehicleSelected(vehicleA.id))
        await LocationRecordingBoundedWaiter.waitUntil("vehicleA waiting") { vehicleRepo.waitingCount == 1 }
        vehicleRepo.holdsLoad = false
        model.send(.vehicleSelected(vehicleB.id))
        await model.waitUntilIdle()
        vehicleRepo.resumeAll(with: .failure(ConnectionSessionRepositoryError.unavailable))
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(model.state.phase, .loaded)
        XCTAssertEqual(model.state.selectedVehicleID, vehicleB.id)

        vehicleRepo.holdsLoad = true
        model.send(.vehicleSelected(vehicleA.id))
        await LocationRecordingBoundedWaiter.waitUntil("account-a waiting") { vehicleRepo.waitingCount == 1 }
        model.send(.accountIdentifierChanged("account-b"))
        vehicleRepo.holdsLoad = false
        model.send(.vehicleSelected(vehicleB.id))
        await model.waitUntilIdle()
        vehicleRepo.resumeAll(with: .success([vehicleA]))
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(model.state.selectedVehicleID, vehicleB.id)

        vehicleRepo.holdsLoad = true
        model.send(.vehicleSelected(vehicleA.id))
        await LocationRecordingBoundedWaiter.waitUntil("filter waiting") { vehicleRepo.waitingCount == 1 }
        model.send(.environmentFilterChanged(.dryAndCalm))
        vehicleRepo.holdsLoad = false
        vehicleRepo.resumeAll(with: .success([vehicleA]))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.profile?.appliedFilter, .dryAndCalm)
    }

    /// `.dismissed` および `.accountIdentifierChanged(nil)` が進行中読込・AI 生成を停止し状態を初期化することを検証します。
    ///
    /// 責務: 画面離脱やサインアウト後の遅延完了が `.idle` 状態を汚染しないことを確認します。
    func testDismissAndAccountNilCancelInFlightTasksAndResetState() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST0000030", name: "DismissCar")
        let vehicleRepo = ConditionModelVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount = ["account-a": [vehicle]]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let session = makeSession(vehicle: vehicle, offset: 10)
        try sessionRepo.save(session)
        rawRepo.entriesBySession[session.id] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: Date(timeIntervalSince1970: 1_011),
                batchElapsedNanoseconds: 1, service: 0x01, pid: 0x0C, payload: [0x0F, 0xA0]
            )
        ]

        vehicleRepo.holdsLoad = true
        let model = makeModel(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo)
        model.send(.accountIdentifierChanged("account-a"))
        model.send(.vehicleSelected(vehicle.id))
        await LocationRecordingBoundedWaiter.waitUntil("load waiting") { vehicleRepo.waitingCount == 1 }
        model.send(.dismissed)
        vehicleRepo.resumeAll(with: .success([vehicle]))
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(model.state, VehicleConditionSummaryState())

        vehicleRepo.holdsLoad = false
        let narrativePort = ScriptedVehicleConditionNarrativePort()
        narrativePort.holdsResponse = true
        let narrativeModel = makeModel(
            vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo, narrativePort: narrativePort
        )
        narrativeModel.send(.accountIdentifierChanged("account-a"))
        narrativeModel.send(.vehicleSelected(vehicle.id))
        await LocationRecordingBoundedWaiter.waitUntil("narrative waiting") { narrativePort.waitingCount == 1 }
        narrativeModel.send(.accountIdentifierChanged(nil))
        narrativePort.resumeAll(with: .unavailable(.cancelled))
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(narrativeModel.state, VehicleConditionSummaryState())
    }

    /// AI 車両総括の自動起動・`.narrativeRequested` 再試行・キャンセル・PII 遮断を検証します。
    ///
    /// 責務: 空データ時の推論回避、生成中重複抑止、フィルタ変更での破棄、および PII フィールド非混入を確認します。
    func testNarrativeRequestedSuccessRetryCancellationAndExcludesPII() async throws {
        let vehicle = VehicleProfile(
            vin: "JF1ZD8SECRET99999", name: "PrivateCarName", manufacturer: "PrivateMaker",
            engineModel: "FA24-SECRET", powertrain: .combustion,
            energySources: [.gasolinePremium], note: "Owner Private Secret Note"
        )
        let vehicleRepo = ConditionModelVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount = ["account-a": [vehicle]]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let envRepo = DrivingEnvironmentSnapshotRepositoryFake()
        let maintRepo = MaintenanceModelRepositoryFake(records: [
            MaintenanceRecord(
                vehicleID: vehicle.id, title: "Secret Shop Oil Change",
                performedAt: Date(timeIntervalSince1970: 86_400 * 8), odometerKilometers: 12_345,
                performer: .shop(name: "SecretGarageName"), notes: "Mechanic Secret Memo",
                workItems: [MaintenanceWorkItem(workType: .periodicReplacement)]
            )
        ])
        let session = makeSession(vehicle: vehicle, offset: 10)
        try sessionRepo.save(session)
        envRepo.seed(try makeDrySnapshot(sessionID: session.id), isPendingRemoteUpload: false)
        let narrativePort = ScriptedVehicleConditionNarrativePort()
        let model = makeModel(
            vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo,
            envRepo: envRepo, maintRepo: maintRepo, narrativePort: narrativePort
        )

        model.send(.accountIdentifierChanged("account-a"))
        model.send(.vehicleSelected(vehicle.id))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.narrativePhase, .idle)
        XCTAssertEqual(narrativePort.callCount, 0)

        narrativePort.nextResult = .unavailable(.generationFailed)
        model.send(.narrativeRequested)
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.narrativePhase, .unavailable(.generationFailed))

        rawRepo.entriesBySession[session.id] = [
            ConnectionSessionRawLogEntry(
                sequence: 1, observedAt: Date(timeIntervalSince1970: 1_011),
                batchElapsedNanoseconds: 1, service: 0x01, pid: 0x0C, payload: [0x0F, 0xA0]
            )
        ]
        var updatedSession = session
        updatedSession.rawLogSummary.recordCount = 2
        try sessionRepo.save(updatedSession)
        narrativePort.holdsResponse = true
        model.send(.refreshRequested)
        await LocationRecordingBoundedWaiter.waitUntil("auto narrative waiting") { narrativePort.waitingCount == 1 }
        model.send(.narrativeRequested)
        await LocationRecordingBoundedWaiter.settle(polls: 5)
        XCTAssertEqual(narrativePort.callCount, 2)

        let fresh = SessionAnalysisNarrative(
            headline: "車両総括完了", summary: "蓄積統計を要約しました。", drivingBehaviorNote: "安定しています。",
            attentionViewpoints: [], jumpSuggestions: [], generatedAt: Date(timeIntervalSince1970: 200)
        )
        narrativePort.holdsResponse = false
        narrativePort.nextResult = .available(fresh)
        model.send(.environmentFilterChanged(.dryAndCalm))
        narrativePort.resumeAll(with: .unavailable(.generationFailed))
        await model.waitUntilIdle()
        XCTAssertEqual(model.state.narrativePhase, .available(fresh))

        let captured = try XCTUnwrap(narrativePort.receivedInputs.last)
        XCTAssertEqual(captured.evaluatedSessionCount, 1)
        let drivetrainTrend = try XCTUnwrap(captured.systemTrends.first { $0.system == .drivetrainLoadThrottle })
        XCTAssertNotNil(drivetrainTrend.representativeMedian)
        let serialized = "\(captured)"
        for secret in ["PrivateCarName", "JF1ZD8SECRET99999", "PrivateMaker", "FA24-SECRET",
                       "Owner Private Secret Note", "Secret Shop Oil Change", "SecretGarageName", "Mechanic Secret Memo"] {
            XCTAssertFalse(serialized.contains(secret))
        }
        XCTAssertEqual(captured.recentMaintenanceEvents.first?.workTypes, [.periodicReplacement])
    }

    private func makeModel(
        vehicleRepo: ConditionModelVehicleRepositoryFake,
        sessionRepo: MutableConnectionSessionRepositoryFake,
        rawRepo: ScriptedSessionLogRawRepository,
        envRepo: DrivingEnvironmentSnapshotRepositoryFake = DrivingEnvironmentSnapshotRepositoryFake(),
        maintRepo: MaintenanceModelRepositoryFake = MaintenanceModelRepositoryFake(),
        narrativePort: (any SessionAnalysisNarrativePort)? = nil
    ) -> VehicleConditionSummaryModel {
        let rpmDef = OBDPIDDefinition(
            service: 0x01, pid: 0x0C, nameKey: "obd.pid.01.0C.name",
            requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
            minimumValue: 0, maximumValue: 16_383.75, sourceURI: "test://rpm", revision: 1
        )
        let useCase = LoadVehicleConditionSummaryUseCase(
            vehicleRepository: vehicleRepo, sessionRepository: sessionRepo,
            rawLogRepository: rawRepo,
            definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: [rpmDef]),
            environmentRepository: envRepo, maintenanceRepository: maintRepo,
            now: { Date(timeIntervalSince1970: 86_400 * 10) }
        )
        return VehicleConditionSummaryModel(loadSummary: useCase, narrativePort: narrativePort)
    }

    private func makeSession(vehicle: VehicleProfile, offset: TimeInterval) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account-a",
            startedAt: Date(timeIntervalSince1970: 1_000 + offset),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = Date(timeIntervalSince1970: 1_050 + offset)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1, byteCount: 64, localState: .available,
            cloudState: .uploaded, manifestDigest: nil, macImportReceipt: nil
        )
        return session
    }

    private func makeDrySnapshot(sessionID: ConnectionSessionID) throws -> DrivingEnvironmentSnapshot {
        let sample = DrivingEnvironmentSample(
            sequence: 0, coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0)),
            observedAt: Date(timeIntervalSince1970: 1_035), distanceFromStartMeters: 1_000, headingDegrees: 0,
            temperatureCelsius: 21.0, humidityRatio: 0.4, pressureHectopascals: 1_013,
            precipitationIntensityMillimetersPerHour: 0.0, windSpeedMetersPerSecond: 2.0,
            windDirectionDegrees: 90, conditionCode: "clear", symbolName: "sun.max", windProjection: nil
        )
        return try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID, accountIdentifier: "account-a", fetchedAt: Date(timeIntervalSince1970: 1_100),
                samplingStrategy: .everyFiveKilometers, totalDistanceMeters: 5_000, samples: [sample]
            )
        )
    }
}
