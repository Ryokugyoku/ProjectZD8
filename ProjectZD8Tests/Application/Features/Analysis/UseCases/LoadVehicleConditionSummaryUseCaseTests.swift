import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LoadVehicleConditionSummaryUseCase` の車両検証・墓石除外・ページング取得・値域除外・指紋キャッシュを検証します。
@MainActor
final class LoadVehicleConditionSummaryUseCaseTests: XCTestCase {
    /// 車両不在および削除済み車両では `LoadError.vehicleNotFound` が送出されることを検証します。
    ///
    /// 責務: 未登録車両・他アカウント車両・`deletedAt != nil` の削除済み車両が総括対象から拒否されることを確認します。
    func testExecuteThrowsVehicleNotFoundWhenMissingOrDeleted() async throws {
        let vehicleRepo = ConditionVehicleRepositoryStub()
        let activeOther = makeVehicle(name: "OtherAccount")
        let deleted = makeVehicle(name: "Deleted", deletedAt: Date(timeIntervalSince1970: 500))
        vehicleRepo.vehiclesByAccount["account-b"] = [activeOther]
        vehicleRepo.vehiclesByAccount["account-a"] = [deleted]
        let useCase = makeUseCase(vehicleRepo: vehicleRepo)

        for targetID in [VehicleID(), activeOther.id, deleted.id] {
            do {
                _ = try await useCase.execute(vehicleID: targetID, accountIdentifier: "account-a")
                XCTFail("不在・削除済み車両でエラーになるべきです")
            } catch let error as LoadVehicleConditionSummaryUseCase.LoadError {
                XCTAssertEqual(error, .vehicleNotFound)
            }
        }
    }

    /// クラウド削除墓石・未終了・`.removed`/`.empty` を除外計上し、`.interrupted` セッションを保持することを検証します。
    ///
    /// 責務: 各状態のセッションが適切な除外カウンタまたは有効母数へ振り分けられ、非保持セッションの Raw 読込を行わないことを確認します。
    func testExecuteExcludesTombstonesUnfinishedAndMissingRawWhileKeepingInterrupted() async throws {
        let vehicle = makeVehicle()
        let otherVehicle = makeVehicle(name: "OtherVehicle")
        let vehicleRepo = ConditionVehicleRepositoryStub(vehiclesByAccount: ["account-a": [vehicle, otherVehicle]])
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()

        let cloudDeleted = makeSession(vehicle: vehicle, startOffset: 10, localState: .available, endReason: .userDisconnected)
        let unfinished = makeSession(vehicle: vehicle, startOffset: 20, ended: false, localState: .available, endReason: nil)
        let removedRaw = makeSession(vehicle: vehicle, startOffset: 30, localState: .removed, endReason: .userDisconnected)
        let emptyRaw = makeSession(vehicle: vehicle, startOffset: 40, localState: .empty, endReason: .userDisconnected)
        let interrupted = makeSession(vehicle: vehicle, startOffset: 50, localState: .available, endReason: .connectionLost)
        let otherVehicleSession = makeSession(vehicle: otherVehicle, startOffset: 60, localState: .available, endReason: .userDisconnected)

        for session in [cloudDeleted, unfinished, removedRaw, emptyRaw, interrupted, otherVehicleSession] {
            try sessionRepo.save(session)
        }
        rawRepo.entriesBySession[interrupted.id] = [
            makeEntry(sequence: 1, offset: 51, pid: 0x0C, payload: [0x0F, 0xA0])
        ]

        var fetchedSessionIDs: Set<ConnectionSessionID> = []
        rawRepo.onEntriesFetch = { sessionID, _ in fetchedSessionIDs.insert(sessionID) }

        let useCase = makeUseCase(
            vehicleRepo: vehicleRepo,
            sessionRepo: sessionRepo,
            rawRepo: rawRepo,
            deletedSessionIDsProvider: { _ in [cloudDeleted.id] }
        )

        let output = try await useCase.execute(vehicleID: vehicle.id, accountIdentifier: "account-a")

        XCTAssertEqual(output.profile.totalSessionCount, 4)
        XCTAssertEqual(output.profile.analyzedSessionCount, 1)
        XCTAssertEqual(output.profile.excludedIncompleteSessionCount, 1)
        XCTAssertEqual(output.profile.excludedRemovedRawSessionCount, 2)
        XCTAssertEqual(output.profile.interruptedIncludedSessionCount, 1)
        XCTAssertEqual(fetchedSessionIDs, [interrupted.id])
        XCTAssertNil(output.cachedSessions[cloudDeleted.id])
    }

    /// Raw ログのチャンク境界越えページング読込と値域外・非有限・未デコードの非 0 埋め除外を検証します。
    ///
    /// 責務: `rawLogBatchSize` を跨ぐカーソルページングが全件取得し、無効値が 0 埋めされず統計から除外されることを確認します。
    func testExecutePagesRawLogsAcrossChunksAndExcludesInvalidSamplesWithoutZeroFill() async throws {
        let vehicle = makeVehicle()
        let vehicleRepo = ConditionVehicleRepositoryStub(vehiclesByAccount: ["account-a": [vehicle]])
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()

        var session = makeSession(vehicle: vehicle, startOffset: 100, localState: .available, endReason: .userDisconnected)
        session.rawLogSummary.recordCount = 6
        try sessionRepo.save(session)

        // 6 件（batchSize: 2 で 3 ページ + 終端空ページ = 4 回読込）
        rawRepo.entriesBySession[session.id] = [
            makeEntry(sequence: 1, offset: 101, pid: 0x0C, payload: [0x0F, 0xA0]), // RPM: 1000
            makeEntry(sequence: 2, offset: 102, pid: 0x0D, payload: [0x28]),       // Speed: 80 (valid)
            makeEntry(sequence: 3, offset: 103, pid: 0x0D, payload: [0xC8]),       // Speed: 400 > max 255 (out of range)
            makeEntry(sequence: 4, offset: 104, pid: 0x05, payload: [0x50]),       // Coolant: A/0 -> eval nil (non-decodable)
            makeEntry(sequence: 5, offset: 105, pid: 0xFE, payload: [0x11]),       // Unknown PID (non-decodable)
            makeEntry(sequence: 6, offset: 106, pid: 0x10, payload: [0x00, 0x64])  // Defined but formula == nil (non-decodable)
        ]

        var cursorHistory: [Int64?] = []
        rawRepo.onEntriesFetch = { _, after in cursorHistory.append(after) }

        let definitions = [
            OBDPIDDefinition(
                service: 0x01, pid: 0x0C, nameKey: "obd.pid.01.0C.name",
                requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
                minimumValue: 0, maximumValue: 16_383.75, sourceURI: "test://rpm", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x0D, nameKey: "obd.pid.01.0D.name",
                requiredByteCount: 1, formula: "A*2", unit: "km/h",
                minimumValue: 0, maximumValue: 255, sourceURI: "test://speed", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x05, nameKey: "obd.pid.01.05.name",
                requiredByteCount: 1, formula: "A/0", unit: "°C",
                minimumValue: -40, maximumValue: 215, sourceURI: "test://div0", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x10, nameKey: "obd.pid.01.10.name",
                requiredByteCount: nil, formula: nil, unit: "g/s",
                minimumValue: 0, maximumValue: 655.35, sourceURI: "test://maf", revision: 1
            )
        ]
        let useCase = makeUseCase(
            vehicleRepo: vehicleRepo,
            sessionRepo: sessionRepo,
            rawRepo: rawRepo,
            definitions: definitions,
            rawLogBatchSize: 2
        )

        let output = try await useCase.execute(vehicleID: vehicle.id, accountIdentifier: "account-a")

        XCTAssertEqual(cursorHistory, [nil, 2, 4, 6])
        let observation = try XCTUnwrap(output.cachedSessions[session.id]?.entry.observation)
        XCTAssertEqual(observation.totalInputRowCount, 6)
        XCTAssertEqual(observation.validNumericSampleCount, 2)
        XCTAssertEqual(observation.excludedOutOfRangeCount, 1)
        XCTAssertEqual(observation.nonDecodableSampleCount, 3)
        XCTAssertNil(observation.metricObservation(for: OBDPIDRequest(service: 0x01, pid: 0x10)))

        let drivetrain = try XCTUnwrap(output.profile.systemProfiles.first { $0.system == .drivetrainLoadThrottle })
        let speedMetric = try XCTUnwrap(drivetrain.primaryMetrics.first { $0.request == OBDPIDRequest(service: 0x01, pid: 0x0D) })
        XCTAssertEqual(speedMetric.accumulatedMedian, 80, accuracy: 0.001)
        XCTAssertEqual(speedMetric.minimumValue, 80, accuracy: 0.001)
        XCTAssertEqual(speedMetric.maximumValue, 80, accuracy: 0.001)
        XCTAssertEqual(output.profile.overallCoverage.excludedOutOfRangeCount, 1)
    }

    /// 環境スナップショット紐付け・環境フィルタ適用・削除済み整備記録除外を検証します。
    ///
    /// 責務: スナップショットの気象集計と環境フィルタ絞り込み、および削除墓石・他車両整備記録の除外を確認します。
    func testExecuteLinksEnvironmentSnapshotsAndExcludesDeletedMaintenanceRecords() async throws {
        let vehicle = makeVehicle()
        let otherVehicle = makeVehicle(name: "Other")
        let vehicleRepo = ConditionVehicleRepositoryStub(vehiclesByAccount: ["account-a": [vehicle, otherVehicle]])
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let envRepo = DrivingEnvironmentSnapshotRepositoryFake()

        let drySession = makeSession(vehicle: vehicle, startOffset: 200, localState: .available, endReason: .userDisconnected)
        let rainSession = makeSession(vehicle: vehicle, startOffset: 300, localState: .available, endReason: .userDisconnected)
        try sessionRepo.save(drySession)
        try sessionRepo.save(rainSession)
        rawRepo.entriesBySession[drySession.id] = [makeEntry(sequence: 1, offset: 201, pid: 0x0C, payload: [0x0F, 0xA0])]
        rawRepo.entriesBySession[rainSession.id] = [makeEntry(sequence: 1, offset: 301, pid: 0x0C, payload: [0x1F, 0x40])]

        envRepo.seed(try makeSnapshot(sessionID: drySession.id, temp: 20.0, precip: 0.0, wind: 2.0), isPendingRemoteUpload: false)
        envRepo.seed(try makeSnapshot(sessionID: rainSession.id, temp: 10.0, precip: 3.5, wind: 9.5), isPendingRemoteUpload: false)

        let activeMaint = MaintenanceRecord(
            vehicleID: vehicle.id, title: "Secret Oil Title",
            performedAt: Date(timeIntervalSince1970: 1_000), notes: "Secret Note",
            workItems: [MaintenanceWorkItem(workType: .periodicReplacement)]
        )
        let deletedMaint = MaintenanceRecord(
            vehicleID: vehicle.id, title: "Deleted Maint",
            performedAt: Date(timeIntervalSince1970: 1_100),
            workItems: [MaintenanceWorkItem(workType: .overhaul)],
            deletedAt: Date(timeIntervalSince1970: 1_200)
        )
        let otherMaint = MaintenanceRecord(
            vehicleID: otherVehicle.id, title: "Other Car Maint",
            performedAt: Date(timeIntervalSince1970: 1_100)
        )
        let maintRepo = MaintenanceModelRepositoryFake(records: [activeMaint, deletedMaint, otherMaint])

        let useCase = makeUseCase(
            vehicleRepo: vehicleRepo, sessionRepo: sessionRepo,
            rawRepo: rawRepo, envRepo: envRepo, maintRepo: maintRepo
        )
        let output = try await useCase.execute(
            vehicleID: vehicle.id,
            accountIdentifier: "account-a",
            environmentFilter: .dryAndCalm
        )

        XCTAssertEqual(output.profile.analyzedSessionCount, 1)
        XCTAssertEqual(output.profile.environmentAggregate.availableSnapshotSessionCount, 2)
        XCTAssertEqual(output.profile.environmentAggregate.dryAndCalmSessionCount, 1)
        XCTAssertEqual(output.profile.environmentAggregate.rainOrStrongWindSessionCount, 1)
        XCTAssertEqual(output.profile.environmentAggregate.rainySessionCount, 1)
        XCTAssertEqual(try XCTUnwrap(output.profile.environmentAggregate.averageTemperatureCelsius), 15.0, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(output.profile.environmentAggregate.maxWindSpeedMetersPerSecond), 9.5, accuracy: 0.01)
        XCTAssertEqual(output.maintenanceRecords.map(\.id), [activeMaint.id])
        XCTAssertEqual(output.profile.recentMaintenanceEvents.count, 1)
        XCTAssertEqual(output.profile.recentMaintenanceEvents.first?.workTypes, [.periodicReplacement])
    }

    /// `SessionFingerprint` による観察キャッシュ再利用とメタ情報・環境変更時の無効化再ビルドを検証します。
    ///
    /// 責務: 同一指紋では Raw 読込がスキップされ、変化したセッションのみ Raw 再読込と観察再構築が走ることを確認します。
    func testExecuteReusesSessionFingerprintCacheAndInvalidatesOnlyChangedSessions() async throws {
        let vehicle = makeVehicle()
        let vehicleRepo = ConditionVehicleRepositoryStub(vehiclesByAccount: ["account-a": [vehicle]])
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let rawRepo = ScriptedSessionLogRawRepository()
        let envRepo = DrivingEnvironmentSnapshotRepositoryFake()

        var sessionA = makeSession(vehicle: vehicle, startOffset: 10, localState: .available, endReason: .userDisconnected)
        let sessionB = makeSession(vehicle: vehicle, startOffset: 20, localState: .available, endReason: .userDisconnected)
        try sessionRepo.save(sessionA)
        try sessionRepo.save(sessionB)
        rawRepo.entriesBySession[sessionA.id] = [makeEntry(sequence: 1, offset: 11, pid: 0x0C, payload: [0x0F, 0xA0])]
        rawRepo.entriesBySession[sessionB.id] = [makeEntry(sequence: 1, offset: 21, pid: 0x0C, payload: [0x1F, 0x40])]

        var fetchedSessions: [ConnectionSessionID] = []
        rawRepo.onEntriesFetch = { sessionID, after in
            if after == nil { fetchedSessions.append(sessionID) }
        }
        let useCase = makeUseCase(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: rawRepo, envRepo: envRepo)

        // 初回実行: 2 セッション読込
        let first = try await useCase.execute(vehicleID: vehicle.id, accountIdentifier: "account-a")
        XCTAssertEqual(Set(fetchedSessions), [sessionA.id, sessionB.id])

        // 2 回目（同一指紋）: Raw 読込 0 回
        fetchedSessions.removeAll()
        let second = try await useCase.execute(
            vehicleID: vehicle.id,
            accountIdentifier: "account-a",
            cachedSessions: first.cachedSessions
        )
        XCTAssertTrue(fetchedSessions.isEmpty)
        XCTAssertEqual(second.cachedSessions, first.cachedSessions)

        // 3 回目: sessionA の vehicleUpdatedAt 変更 + sessionB の環境スナップショット追加 -> 変更分の指紋が更新される
        sessionA.vehicleUpdatedAt = Date(timeIntervalSince1970: 9_999)
        try sessionRepo.save(sessionA)
        envRepo.seed(try makeSnapshot(sessionID: sessionB.id, temp: 24.0, precip: 0.0, wind: 1.5), isPendingRemoteUpload: false)
        fetchedSessions.removeAll()

        let third = try await useCase.execute(
            vehicleID: vehicle.id,
            accountIdentifier: "account-a",
            cachedSessions: second.cachedSessions
        )
        XCTAssertEqual(Set(fetchedSessions), [sessionA.id, sessionB.id])
        XCTAssertNotEqual(third.cachedSessions[sessionA.id]?.fingerprint, second.cachedSessions[sessionA.id]?.fingerprint)
        XCTAssertNotEqual(third.cachedSessions[sessionB.id]?.fingerprint, second.cachedSessions[sessionB.id]?.fingerprint)

        // rebuildProfile は I/O なしでフィルタ再集計を行う
        fetchedSessions.removeAll()
        let rebuilt = await useCase.rebuildProfile(
            vehicle: third.vehicleProfile,
            cachedSessions: third.cachedSessions,
            maintenanceRecords: third.maintenanceRecords,
            environmentFilter: .dryAndCalm
        )
        XCTAssertTrue(fetchedSessions.isEmpty)
        XCTAssertEqual(rebuilt?.appliedFilter, .dryAndCalm)
        XCTAssertEqual(rebuilt?.analyzedSessionCount, 1)
    }

    /// 削除マーカー取得の非キャンセル失敗はフォールバックし、`CancellationError` とストレージエラーは伝播することを検証します。
    ///
    /// 責務: オフライン時の削除マーカー失敗耐性と、キャンセル・保存先例外の適切な送出を確認します。
    func testExecuteFallsBackOnDeletedProviderFailureAndPropagatesCancellation() async throws {
        let vehicle = makeVehicle()
        let vehicleRepo = ConditionVehicleRepositoryStub(vehiclesByAccount: ["account-a": [vehicle]])
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let session = makeSession(vehicle: vehicle, startOffset: 10, localState: .available, endReason: .userDisconnected)
        try sessionRepo.save(session)

        let resilient = makeUseCase(
            vehicleRepo: vehicleRepo,
            sessionRepo: sessionRepo,
            rawRepo: ScriptedSessionLogRawRepository(),
            deletedSessionIDsProvider: { _ in throw CocoaError(.fileReadUnknown) }
        )
        let output = try await resilient.execute(vehicleID: vehicle.id, accountIdentifier: "account-a")
        XCTAssertEqual(output.profile.totalSessionCount, 1)

        let cancelling = makeUseCase(
            vehicleRepo: vehicleRepo,
            sessionRepo: sessionRepo,
            rawRepo: ScriptedSessionLogRawRepository(),
            deletedSessionIDsProvider: { _ in throw CancellationError() }
        )
        do {
            _ = try await cancelling.execute(vehicleID: vehicle.id, accountIdentifier: "account-a")
            XCTFail("CancellationError が伝播するべきです")
        } catch is CancellationError {}

        let failingRawRepo = ScriptedSessionLogRawRepository()
        failingRawRepo.onEntriesFetch = { _, _ in throw ConnectionSessionRepositoryError.unavailable }
        let rawStorageFailing = makeUseCase(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo, rawRepo: failingRawRepo)
        do {
            _ = try await rawStorageFailing.execute(vehicleID: vehicle.id, accountIdentifier: "account-a")
            XCTFail("Raw ログストレージエラーが伝播するべきです")
        } catch let error as ConnectionSessionRepositoryError {
            XCTAssertEqual(error, .unavailable)
        }

        vehicleRepo.loadError = ConnectionSessionRepositoryError.unavailable
        let vehicleStorageFailing = makeUseCase(vehicleRepo: vehicleRepo, sessionRepo: sessionRepo)
        do {
            _ = try await vehicleStorageFailing.execute(vehicleID: vehicle.id, accountIdentifier: "account-a")
            XCTFail("車両ストレージエラーが伝播するべきです")
        } catch let error as ConnectionSessionRepositoryError {
            XCTAssertEqual(error, .unavailable)
        }
    }

    private func makeUseCase(
        vehicleRepo: ConditionVehicleRepositoryStub,
        sessionRepo: MutableConnectionSessionRepositoryFake? = nil,
        rawRepo: ScriptedSessionLogRawRepository? = nil,
        definitions: [OBDPIDDefinition] = [
            OBDPIDDefinition(
                service: 0x01, pid: 0x0C, nameKey: "obd.pid.01.0C.name",
                requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
                minimumValue: 0, maximumValue: 16_383.75, sourceURI: "test://rpm", revision: 1
            )
        ],
        envRepo: DrivingEnvironmentSnapshotRepositoryFake = DrivingEnvironmentSnapshotRepositoryFake(),
        maintRepo: MaintenanceModelRepositoryFake = MaintenanceModelRepositoryFake(),
        deletedSessionIDsProvider: (@MainActor (String) async throws -> Set<ConnectionSessionID>)? = nil,
        rawLogBatchSize: Int = 512
    ) -> LoadVehicleConditionSummaryUseCase {
        LoadVehicleConditionSummaryUseCase(
            vehicleRepository: vehicleRepo,
            sessionRepository: sessionRepo ?? MutableConnectionSessionRepositoryFake(),
            rawLogRepository: rawRepo ?? ScriptedSessionLogRawRepository(),
            definitionRepository: StaticSessionLogDefinitionRepository(definitionsList: definitions),
            environmentRepository: envRepo,
            maintenanceRepository: maintRepo,
            deletedSessionIDsProvider: deletedSessionIDsProvider,
            rawLogBatchSize: rawLogBatchSize,
            now: { Date(timeIntervalSince1970: 86_400 * 10) }
        )
    }

    private func makeVehicle(name: String = "BRZ", deletedAt: Date? = nil) -> VehicleProfile {
        VehicleProfile(
            vin: "JF1ZD8TEST0000001",
            name: name,
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            modelYear: 2024,
            deletedAt: deletedAt
        )
    }

    private func makeSession(
        vehicle: VehicleProfile,
        startOffset: TimeInterval,
        ended: Bool = true,
        localState: ConnectionSessionLocalRawState,
        endReason: ConnectionSessionEndReason?
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account-a",
            startedAt: Date(timeIntervalSince1970: 1_000 + startOffset),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        if ended {
            session.endedAt = Date(timeIntervalSince1970: 1_050 + startOffset)
        }
        session.endReason = endReason
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: localState == .available ? 1 : 0,
            byteCount: 64,
            localState: localState,
            cloudState: .uploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        return session
    }

    private func makeEntry(sequence: Int64, offset: TimeInterval, pid: UInt8, payload: [UInt8]) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: sequence,
            observedAt: Date(timeIntervalSince1970: 1_000 + offset),
            batchElapsedNanoseconds: UInt64(sequence),
            service: 0x01,
            pid: UInt16(pid),
            payload: payload
        )
    }

    private func makeSnapshot(
        sessionID: ConnectionSessionID,
        temp: Double,
        precip: Double,
        wind: Double
    ) throws -> DrivingEnvironmentSnapshot {
        let sample = DrivingEnvironmentSample(
            sequence: 0,
            coordinate: try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0)),
            observedAt: Date(timeIntervalSince1970: 1_200),
            distanceFromStartMeters: 1_000,
            headingDegrees: 0,
            temperatureCelsius: temp,
            humidityRatio: 0.5,
            pressureHectopascals: 1_013,
            precipitationIntensityMillimetersPerHour: precip,
            windSpeedMetersPerSecond: wind,
            windDirectionDegrees: 90,
            conditionCode: "clear",
            symbolName: "sun.max",
            windProjection: nil
        )
        return try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "account-a",
                fetchedAt: Date(timeIntervalSince1970: 1_500),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 5_000,
                samples: [sample]
            )
        )
    }
}

/// 削除済み車両を含めた返却検証も可能なテスト用車両リポジトリスタブです。
@MainActor
private final class ConditionVehicleRepositoryStub: VehicleRepository {
    var vehiclesByAccount: [String: [VehicleProfile]]
    var loadError: Error?

    init(vehiclesByAccount: [String: [VehicleProfile]] = [:]) {
        self.vehiclesByAccount = vehiclesByAccount
    }

    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        if let loadError { throw loadError }
        return vehiclesByAccount[accountIdentifier] ?? []
    }

    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        if let loadError { throw loadError }
        return vehiclesByAccount[accountIdentifier] ?? []
    }

    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {}
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {}
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {}
    func deleteAllVehicles(for accountIdentifier: String) async throws {}
}
