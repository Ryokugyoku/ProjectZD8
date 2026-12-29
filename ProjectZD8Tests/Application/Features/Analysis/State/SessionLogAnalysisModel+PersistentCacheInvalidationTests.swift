import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLogAnalysisModel` の単一セッション永続キャッシュにおける定義・設定・環境・車両属性・版・アカウント無効化を検証します。
extension SessionLogAnalysisModelTests {
    /// 定義改訂・採用元変更・環境スナップショット追加・車両属性変更でキャッシュが無効化され再保存されることを検証します。
    ///
    /// 責務: 各種依存コンテキスト変更時にキャッシュミスし、Raw 再デコードと新ダイジェスト保存が実行されることを確認します。
    func testPersistentCacheInvalidatesOnDefinitionPreferenceEnvironmentAndVehicleChanges() async throws {
        let base = Date(timeIntervalSince1970: 1_720_000_000)
        var vehicle = VehicleProfile(
            vin: "JF1ZD8CACHE000001", name: "BRZ ZD8", modelYear: 2023, modelCode: "ZD8"
        )
        let session = makeEndedSession(base: base, localState: .available, vehicle: vehicle)
        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = makeInvalidationEntries(base: base)
        let defRepo = MutableCacheDefinitionRepository(definitionsList: makeInvalidationDefinitions(coolantRevision: 1))
        let prefRepo = MutableCacheMetricPreferenceRepository()
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount["account-a"] = [vehicle]
        let envPort = SessionEnvironmentWeatherPortFake()
        let cachePort = SingleSessionPersistentCacheFake()

        let selectAndWait: () async throws -> (SessionLogAnalysisModel, String) = {
            let model = self.makePersistentModel(
                rawRepo: rawRepo, defRepo: defRepo, cachePort: cachePort,
                vehicleRepository: vehicleRepo, metricPreferenceRepository: prefRepo, environmentPort: envPort
            )
            model.send(.accountIdentifierChanged("account-a"))
            model.send(.sessionSelected(session))
            await model.waitUntilIdle()
            XCTAssertEqual(model.state.phase, .loaded)
            let digest = try XCTUnwrap(cachePort.saveCalls.last?.3)
            return (model, digest)
        }

        let (_, digest0) = try await selectAndWait()
        XCTAssertEqual(rawRepo.entryCountCalls, 1)
        XCTAssertEqual(cachePort.saveCalls.count, 1)

        // 1. PID 定義改訂で無効化・再デコード・新ダイジェスト保存
        defRepo.definitionsList = makeInvalidationDefinitions(coolantRevision: 2)
        let (_, digest1) = try await selectAndWait()
        XCTAssertEqual(rawRepo.entryCountCalls, 2)
        XCTAssertEqual(cachePort.saveCalls.count, 2)
        XCTAssertNotEqual(digest1, digest0)

        // 2. metricPreferences 変更で無効化・再デコード・新ダイジェスト保存
        prefRepo.preferencesByVehicle[vehicle.id] = [
            CanonicalMetricPreference(
                vehicleID: vehicle.id,
                canonicalMetricKey: CanonicalMetricKey.engineCoolantTemperature.rawValue,
                preferredRequest: OBDPIDRequest(service: 0x22, pid: 0x1005, header: 0x7E0),
                updatedAt: base.addingTimeInterval(60)
            )
        ]
        let (_, digest2) = try await selectAndWait()
        XCTAssertEqual(rawRepo.entryCountCalls, 3)
        XCTAssertEqual(cachePort.saveCalls.count, 3)
        XCTAssertNotEqual(digest2, digest1)

        // 3. 走行環境スナップショット追加で無効化・再デコード・新ダイジェスト保存
        let snapshot = try makeCacheEnvironmentSnapshot(sessionID: session.id, account: "account-a", base: base)
        envPort.savedResults[session.id] = .available(snapshot)
        let (_, digest3) = try await selectAndWait()
        XCTAssertEqual(rawRepo.entryCountCalls, 4)
        XCTAssertEqual(cachePort.saveCalls.count, 4)
        XCTAssertNotEqual(digest3, digest2)

        // 4. 車両属性（modelYear）変更で無効化・再デコード・新ダイジェスト保存
        vehicle.modelYear = 2024
        vehicleRepo.vehiclesByAccount["account-a"] = [vehicle]
        let (_, digest4) = try await selectAndWait()
        XCTAssertEqual(rawRepo.entryCountCalls, 5)
        XCTAssertEqual(cachePort.saveCalls.count, 5)
        XCTAssertNotEqual(digest4, digest3)
    }

    /// 走行距離変更・`schemaVersion` 不一致・別アカウント切替時にキャッシュが非ヒット／再構築されることを検証します。
    ///
    /// 責務: アカウント分離と `schemaVersion`・走行距離変化の無効化統合を確認します。
    func testPersistentCacheIsolatesAccountsAndInvalidatesOnSchemaOrDistanceChange() async throws {
        let base = Date(timeIntervalSince1970: 1_720_000_000)
        let rawRepo = ScriptedSessionLogRawRepository()
        var session = makeEndedSession(base: base, localState: .available)
        rawRepo.entriesBySession[session.id] = makeRichCacheEntries(base: base)
        let cachePort = SingleSessionPersistentCacheFake()

        let runSelect: (String, ConnectionSession) async throws -> String = { account, targetSession in
            let model = self.makePersistentModel(rawRepo: rawRepo, definitions: self.makeCacheDefinitions(), cachePort: cachePort)
            model.send(.accountIdentifierChanged(account))
            model.send(.sessionSelected(targetSession))
            await model.waitUntilIdle()
            XCTAssertEqual(model.state.phase, .loaded)
            return try XCTUnwrap(cachePort.saveCalls.last?.3)
        }

        let digest0 = try await runSelect("account-a", session)
        XCTAssertEqual(rawRepo.entryCountCalls, 1)

        // 走行距離変化で別ダイジェストとなりミス＆再保存
        session.endingOdometerKilometers = 115.0
        let digest1 = try await runSelect("account-a", session)
        XCTAssertEqual(rawRepo.entryCountCalls, 2)
        XCTAssertEqual(cachePort.saveCalls.count, 2)
        XCTAssertNotEqual(digest1, digest0)

        // schemaVersion 不一致でミス＆現行版で再保存
        var stored = try XCTUnwrap(cachePort.entries[session.id])
        stored.schemaVersion = 999
        cachePort.entries[session.id] = stored
        let digest2 = try await runSelect("account-a", session)
        XCTAssertEqual(rawRepo.entryCountCalls, 3)
        XCTAssertEqual(cachePort.saveCalls.count, 3)
        XCTAssertEqual(digest2, digest1)
        XCTAssertEqual(cachePort.entries[session.id]?.schemaVersion, AnalysisCacheReusePolicy.currentSchemaVersion)

        // 別アカウントでは account-a キャッシュにヒットせず通常デコード＆account-b 用に保存
        _ = try await runSelect("account-b", session)
        XCTAssertEqual(rawRepo.entryCountCalls, 4)
        XCTAssertEqual(cachePort.saveCalls.last?.1, "account-b")
        XCTAssertEqual(cachePort.entries[session.id]?.accountIdentifier, "account-b")
    }

    // MARK: - Invalidation Helpers

    private func makeInvalidationEntries(base: Date) -> [ConnectionSessionRawLogEntry] {
        makeRichCacheEntries(base: base) + [
            ConnectionSessionRawLogEntry(
                sequence: 7, observedAt: base.addingTimeInterval(7), batchElapsedNanoseconds: 7_000,
                service: 0x22, pid: 0x1005, header: 0x7E0, payload: [0x87]
            )
        ]
    }

    private func makeInvalidationDefinitions(coolantRevision: Int) -> [OBDPIDDefinition] {
        [
            OBDPIDDefinition(
                service: 0x01, pid: 0x0C, nameKey: "pid.rpm",
                requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
                minimumValue: 0, maximumValue: 16_383.75, sourceURI: "test://rpm", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x0D, nameKey: "pid.speed",
                requiredByteCount: 1, formula: "A", unit: "km/h",
                minimumValue: 0, maximumValue: 255, sourceURI: "test://speed", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x05,
                canonicalMetricKey: CanonicalMetricKey.engineCoolantTemperature.rawValue,
                nameKey: "pid.coolant", requiredByteCount: 1,
                formula: coolantRevision == 1 ? "A-40" : "A-35", unit: "°C",
                minimumValue: -40, maximumValue: 215, sourceURI: "test://coolant", revision: coolantRevision
            ),
            OBDPIDDefinition(
                service: 0x22, pid: 0x1005, header: 0x7E0, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.engineCoolantTemperature.rawValue,
                nameKey: "pid.coolant.ext", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, verificationStatus: .verified,
                masterSource: .cloudkitPublic, sourceURI: "test://coolant-ext", revision: 1
            )
        ]
    }

    private func makeCacheEnvironmentSnapshot(
        sessionID: ConnectionSessionID, account: String, base: Date
    ) throws -> DrivingEnvironmentSnapshot {
        let coord = try XCTUnwrap(GeoCoordinate(latitude: 35.6, longitude: 139.7))
        let sample = DrivingEnvironmentSample(
            sequence: 0, coordinate: coord, observedAt: base, distanceFromStartMeters: 0,
            temperatureCelsius: 22.0, humidityRatio: 0.5, pressureHectopascals: 1013.0,
            precipitationIntensityMillimetersPerHour: 0.0, windSpeedMetersPerSecond: 1.0,
            windDirectionDegrees: 0.0, conditionCode: "clear", symbolName: "sun.max"
        )
        return try XCTUnwrap(DrivingEnvironmentSnapshot(
            sessionID: sessionID, accountIdentifier: account, fetchedAt: base.addingTimeInterval(50),
            samplingStrategy: .everyFiveKilometers, totalDistanceMeters: 5_000, samples: [sample]
        ))
    }
}

private final class MutableCacheDefinitionRepository: OBDPIDDefinitionRepository, @unchecked Sendable {
    var definitionsList: [OBDPIDDefinition]
    init(definitionsList: [OBDPIDDefinition]) { self.definitionsList = definitionsList }
    func definitions() throws -> [OBDPIDDefinition] { definitionsList }
    func upsert(_ definition: OBDPIDDefinition) throws {}
    func definition(service: UInt8, pid: UInt16, header: UInt16?) throws -> OBDPIDDefinition? { nil }
}

@MainActor
private final class MutableCacheMetricPreferenceRepository: VehiclePIDMetricPreferenceRepository {
    var preferencesByVehicle: [VehicleID: [CanonicalMetricPreference]] = [:]
    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference] { preferencesByVehicle[vehicleID] ?? [] }
    func savePreference(_ preference: CanonicalMetricPreference) throws {}
    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws {}
    func deletePreferences(for vehicleID: VehicleID) throws {}
}
