import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LoadAnalysisWorkspaceDataUseCase` の永続キャッシュ経路における定義・設定無効化とアカウント・版分離を検証します。
extension LoadAnalysisWorkspaceDataUseCaseTests {
    /// メモリキャッシュ空の状態で定義改訂・`metricPreferences` 変更時に永続キャッシュが無効化され再構築・再保存されることを検証します。
    ///
    /// 責務: 永続キャッシュ復元後の指紋不一致検知、Raw 再デコード、更新 `upsert`、再保存後のキャッシュヒットを一貫確認します。
    func testPersistentCacheInvalidatesOnDefinitionAndMetricPreferenceChanges() async throws {
        let env = try makeInvalidationEnvironment()
        let first = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.sessionID])
        XCTAssertEqual(try XCTUnwrap(first.snapshot.drivetrain.atfTemperature).maxTemperatureCelsius, 100.0, accuracy: 0.01)
        XCTAssertEqual(env.cachePort.upsertCalls.count, 1)

        // 1. 定義改訂後、メモリキャッシュ空で実行すると永続キャッシュを無効化して再デコード＆再保存する
        env.fetchedSessionIDs.removeAll()
        env.cachePort.upsertCalls.removeAll()
        env.defRepo.definitionsList = makeInvalidationDefinitions(atfFormula: "A-30", atfRevision: 2)
        let afterRevision = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.sessionID])
        XCTAssertEqual(try XCTUnwrap(afterRevision.snapshot.drivetrain.atfTemperature).maxTemperatureCelsius, 110.0, accuracy: 0.01)
        XCTAssertEqual(env.cachePort.upsertCalls.count, 1)

        env.fetchedSessionIDs.removeAll()
        env.cachePort.upsertCalls.removeAll()
        let hitAfterRevision = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertTrue(env.fetchedSessionIDs.isEmpty)
        XCTAssertTrue(env.cachePort.upsertCalls.isEmpty)
        XCTAssertEqual(try XCTUnwrap(hitAfterRevision.snapshot.drivetrain.atfTemperature).maxTemperatureCelsius, 110.0, accuracy: 0.01)

        // 2. 手動採用元変更後、メモリキャッシュ空で実行すると永続キャッシュを無効化して再デコード＆再保存する
        env.prefRepo.preferencesByVehicle[env.vehicle.id] = [
            CanonicalMetricPreference(
                vehicleID: env.vehicle.id,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                preferredRequest: OBDPIDRequest(service: 0x21, pid: 0x17),
                updatedAt: env.baseDate.addingTimeInterval(200)
            )
        ]
        let afterPref = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.sessionID])
        XCTAssertEqual(try XCTUnwrap(afterPref.snapshot.drivetrain.atfTemperature).maxTemperatureCelsius, 80.0, accuracy: 0.01)
        XCTAssertEqual(env.cachePort.upsertCalls.count, 1)

        env.fetchedSessionIDs.removeAll()
        env.cachePort.upsertCalls.removeAll()
        let hitAfterPref = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertTrue(env.fetchedSessionIDs.isEmpty)
        XCTAssertTrue(env.cachePort.upsertCalls.isEmpty)
        XCTAssertEqual(try XCTUnwrap(hitAfterPref.snapshot.drivetrain.atfTemperature).maxTemperatureCelsius, 80.0, accuracy: 0.01)
    }

    /// 永続キャッシュが `accountIdentifier` と `schemaVersion` で分離され、不一致時は非ヒット・再構築されることを検証します。
    ///
    /// 責務: `loadWorkspaceSessions` / `upsertWorkspaceSessions` への引数伝播および旧版・別アカウント非混入を確認します。
    func testPersistentCacheIsolatesAccountsAndSchemaVersions() async throws {
        let env = try makeInvalidationEnvironment()
        _ = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        let savedPayload = try XCTUnwrap(env.cachePort.upsertCalls.last?.sessions.first { $0.sessionID == env.sessionID })
        XCTAssertEqual(env.cachePort.loadCalls.last?.accountIdentifier, env.account)
        XCTAssertEqual(env.cachePort.loadCalls.last?.schemaVersion, AnalysisCacheReusePolicy.currentSchemaVersion)

        // schemaVersion 不一致エントリはヒットせず現行 schemaVersion で再保存される
        env.cachePort.setPayload(
            payload: savedPayload,
            accountIdentifier: env.account,
            schemaVersion: AnalysisCacheReusePolicy.currentSchemaVersion + 1
        )
        env.fetchedSessionIDs.removeAll()
        env.cachePort.upsertCalls.removeAll()
        _ = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: env.account)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.sessionID])
        XCTAssertEqual(env.cachePort.upsertCalls.last?.accountIdentifier, env.account)
        XCTAssertEqual(env.cachePort.upsertCalls.last?.schemaVersion, AnalysisCacheReusePolicy.currentSchemaVersion)

        // 別アカウントではアカウント A のキャッシュが存在してもヒットせず再デコード＆アカウント B として保存される
        let accountB = "workspace-persistent-cache-account-b"
        env.vehicleRepo.vehiclesByAccount[accountB] = [env.vehicle]
        let existing = try XCTUnwrap(env.sessionRepo.sessions(for: env.account).first)
        var sessionB = ConnectionSession(
            id: existing.id,
            accountIdentifier: accountB,
            startedAt: existing.startedAt,
            vehicle: existing.vehicle
        )
        sessionB.endedAt = existing.endedAt
        sessionB.endReason = existing.endReason
        sessionB.rawLogSummary = existing.rawLogSummary
        try env.sessionRepo.save(sessionB)
        env.fetchedSessionIDs.removeAll()
        env.cachePort.upsertCalls.removeAll()
        _ = try await env.useCase.execute(vehicleID: env.vehicle.id, accountIdentifier: accountB)
        XCTAssertEqual(Set(env.fetchedSessionIDs), [env.sessionID])
        XCTAssertEqual(env.cachePort.loadCalls.last?.accountIdentifier, accountB)
        XCTAssertEqual(env.cachePort.upsertCalls.last?.accountIdentifier, accountB)
    }

    // MARK: - Helpers

    private final class InvalidationCacheEnvironment {
        let account = "workspace-persistent-cache-account"
        let baseDate: Date
        let vehicle: VehicleProfile
        let sessionID: ConnectionSessionID
        let vehicleRepo: AnalysisWorkspaceVehicleRepositoryFake
        let sessionRepo: MutableConnectionSessionRepositoryFake
        let rawRepo: ScriptedSessionLogRawRepository
        let defRepo: PersistentCacheMutableDefinitionRepo
        let prefRepo: PersistentCacheMutablePreferenceRepo
        let cachePort: WorkspacePersistentCacheFake
        let useCase: LoadAnalysisWorkspaceDataUseCase
        var fetchedSessionIDs: [ConnectionSessionID] = []

        init(
            baseDate: Date,
            vehicle: VehicleProfile,
            sessionID: ConnectionSessionID,
            vehicleRepo: AnalysisWorkspaceVehicleRepositoryFake,
            sessionRepo: MutableConnectionSessionRepositoryFake,
            rawRepo: ScriptedSessionLogRawRepository,
            defRepo: PersistentCacheMutableDefinitionRepo,
            prefRepo: PersistentCacheMutablePreferenceRepo,
            cachePort: WorkspacePersistentCacheFake,
            useCase: LoadAnalysisWorkspaceDataUseCase
        ) {
            self.baseDate = baseDate
            self.vehicle = vehicle
            self.sessionID = sessionID
            self.vehicleRepo = vehicleRepo
            self.sessionRepo = sessionRepo
            self.rawRepo = rawRepo
            self.defRepo = defRepo
            self.prefRepo = prefRepo
            self.cachePort = cachePort
            self.useCase = useCase
        }
    }

    private func makeInvalidationEnvironment() throws -> InvalidationCacheEnvironment {
        let base = Date(timeIntervalSince1970: 1_750_000_000)
        let vehicle = VehicleProfile(vin: "JF1ZD8PCACHE99999", name: "BRZ ZD8", modelYear: 2023, modelCode: "ZD8")
        let account = "workspace-persistent-cache-account"
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[account] = [vehicle]

        let session = makeCacheSession(vehicle: vehicle, offset: 100, ended: true, localState: .available, baseDate: base)
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        try sessionRepo.save(session)

        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = [
            makeCacheEntry(seq: 1, offset: 101, pid: 0x0C, payload: [0x17, 0x70], baseDate: base),
            makeCacheEntry(seq: 2, offset: 102, pid: 0x0D, payload: [0x3C], baseDate: base),
            ConnectionSessionRawLogEntry(
                sequence: 3, observedAt: base.addingTimeInterval(103), batchElapsedNanoseconds: 300_000,
                service: 0x21, pid: 0x17, payload: [0x78]
            ),
            ConnectionSessionRawLogEntry(
                sequence: 4, observedAt: base.addingTimeInterval(104), batchElapsedNanoseconds: 400_000,
                service: 0x22, pid: 0x10D2, header: 0x7A3, payload: [0x8C]
            )
        ]

        let defRepo = PersistentCacheMutableDefinitionRepo(
            definitionsList: makeInvalidationDefinitions(atfFormula: "A-40", atfRevision: 1)
        )
        let prefRepo = PersistentCacheMutablePreferenceRepo()
        let cachePort = WorkspacePersistentCacheFake()
        let capRepo = AnalysisCapabilityRepositoryFake()
        capRepo.capabilitiesByVehicleID[vehicle.id] = [
            VehiclePIDCapability(
                vehicleID: vehicle.id, request: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3),
                isCollectionEnabled: true, discoveredAt: base
            )
        ]
        let useCase = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepo, sessionRepository: sessionRepo, rawLogRepository: rawRepo,
            definitionRepository: defRepo, capabilityRepository: capRepo, metricPreferenceRepository: prefRepo,
            environmentRepository: AnalysisEnvironmentRepositoryFake(), locationRepository: AnalysisLocationRepositoryFake(),
            maintenanceReadPort: AnalysisMaintenanceReadPortFake(), roadRegulationPort: AnalysisRoadRegulationSummaryPortFake(),
            sessionCachePort: cachePort, now: { base.addingTimeInterval(500) }
        )
        let env = InvalidationCacheEnvironment(
            baseDate: base, vehicle: vehicle, sessionID: session.id, vehicleRepo: vehicleRepo,
            sessionRepo: sessionRepo, rawRepo: rawRepo, defRepo: defRepo, prefRepo: prefRepo,
            cachePort: cachePort, useCase: useCase
        )
        rawRepo.onEntriesFetch = { [weak env] id, _ in env?.fetchedSessionIDs.append(id) }
        return env
    }

    private func makeInvalidationDefinitions(atfFormula: String, atfRevision: Int) -> [OBDPIDDefinition] {
        [
            OBDPIDDefinition(
                service: 0x01, pid: 0x0C, nameKey: "obd.pid.01.0C.name",
                requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
                minimumValue: 0, maximumValue: 16_383.75, sourceURI: "t://rpm", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x0D, nameKey: "obd.pid.01.0D.name",
                requiredByteCount: 1, formula: "A", unit: "km/h",
                minimumValue: 0, maximumValue: 255, sourceURI: "t://spd", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x21, pid: 0x17, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                nameKey: "obd.pid.21.17.name", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, masterSource: .bundled, sourceURI: "t://legacy", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                nameKey: "obd.pid.22.10D2.name", requiredByteCount: 1, formula: atfFormula, unit: "°C",
                minimumValue: -40, maximumValue: 215, verificationStatus: .verified,
                masterSource: .cloudkitPublic, sourceURI: "t://ext", revision: atfRevision
            )
        ]
    }
}

private final class PersistentCacheMutableDefinitionRepo: OBDPIDDefinitionRepository, @unchecked Sendable {
    var definitionsList: [OBDPIDDefinition]
    init(definitionsList: [OBDPIDDefinition]) { self.definitionsList = definitionsList }
    func definitions() throws -> [OBDPIDDefinition] { definitionsList }
    func upsert(_ definition: OBDPIDDefinition) throws {}
    func definition(service: UInt8, pid: UInt16, header: UInt16?) throws -> OBDPIDDefinition? { nil }
}

@MainActor
private final class PersistentCacheMutablePreferenceRepo: VehiclePIDMetricPreferenceRepository {
    var preferencesByVehicle: [VehicleID: [CanonicalMetricPreference]] = [:]
    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference] { preferencesByVehicle[vehicleID] ?? [] }
    func savePreference(_ preference: CanonicalMetricPreference) throws {}
    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws {}
    func deletePreferences(for vehicleID: VehicleID) throws {}
}
