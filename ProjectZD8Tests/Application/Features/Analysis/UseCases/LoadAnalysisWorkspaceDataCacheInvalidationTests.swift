import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LoadAnalysisWorkspaceDataUseCase` の定義改訂・新規追加・手動採用元切替によるキャッシュ自動無効化と `at_fluid_temperature` 集計を検証します。
@MainActor
final class LoadAnalysisWorkspaceDataCacheInvalidationTests: XCTestCase {
    private static let account = "workspace-cache-invalidation-account"
    private let baseDate = Date(timeIntervalSince1970: 1_750_000_000)
    private let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
    private let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
    private let experimentalPID = OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7B0)

    /// 定義改訂・採用元切替・空キャッシュへの新規定義追加時にキャッシュが自動無効化され再抽出されることを検証します。
    ///
    /// 責務: `requiredPIDRequests` 動的抽出、`0x22 0x10D2` 優先採用、`usedPIDs` メタデータ、`.experimental` 除外を一貫確認します。
    func testCacheInvalidatesOnDefinitionRevisionPreferenceSwitchAndNewDefinition() async throws {
        let fixture = try makeFixture()
        let recorder = FetchRecorder()
        fixture.rawRepo.onEntriesFetch = { id, _ in recorder.sessions.append(id) }

        let first = try await fixture.useCase.execute(
            vehicleID: fixture.vehicle.id,
            accountIdentifier: Self.account
        )
        XCTAssertEqual(Set(recorder.sessions), [fixture.sessionID])
        XCTAssertTrue(first.snapshot.supportsCanonicalMetric(.atFluidTemperature))
        let firstATF = try XCTUnwrap(first.snapshot.drivetrain.atfTemperature)
        XCTAssertEqual(firstATF.maxTemperatureCelsius, 100.0, accuracy: 0.01)
        XCTAssertEqual(firstATF.evidence.usedPIDs.first?.request, extendedATF)
        XCTAssertEqual(firstATF.evidence.usedPIDs.first?.hexCode, "7A3 / 22 10D2")
        let firstPres = DrivetrainAnalysisPresentation.build(from: first.snapshot, vehicleProfile: fixture.vehicle)
        XCTAssertEqual(firstPres.atfTemperatureSection.inspector?.pidItems.first?.definitionRevision, 1)
        XCTAssertEqual(
            firstPres.atfTemperatureSection.inspector?.pidItems.first?.masterSourceKey,
            "analysis.inspector.source.cloudkit_public"
        )
        let cachedSamples = try XCTUnwrap(first.cachedSessions[fixture.sessionID]?.telemetrySamples)
        XCTAssertFalse(cachedSamples.contains { $0.request == experimentalPID })

        recorder.sessions.removeAll()
        _ = try await fixture.useCase.execute(
            vehicleID: fixture.vehicle.id,
            accountIdentifier: Self.account,
            cachedSessions: first.cachedSessions
        )
        XCTAssertTrue(recorder.sessions.isEmpty, "未変更時はキャッシュを再利用すべきです")

        // 1. 定義改訂（rev.1 → rev.2, 数式 A-40 → A-30）でキャッシュ自動無効化
        fixture.defRepo.definitionsList = makeBaseDefinitions(atfFormula: "A-30", atfRevision: 2)
        let afterRevision = try await fixture.useCase.execute(
            vehicleID: fixture.vehicle.id,
            accountIdentifier: Self.account,
            cachedSessions: first.cachedSessions
        )
        XCTAssertEqual(Set(recorder.sessions), [fixture.sessionID])
        let rev2ATF = try XCTUnwrap(afterRevision.snapshot.drivetrain.atfTemperature)
        XCTAssertEqual(rev2ATF.maxTemperatureCelsius, 110.0, accuracy: 0.01)
        let rev2Pres = DrivetrainAnalysisPresentation.build(from: afterRevision.snapshot, vehicleProfile: fixture.vehicle)
        XCTAssertEqual(rev2Pres.atfTemperatureSection.inspector?.pidItems.first?.definitionRevision, 2)

        // 2. 手動採用元を旧 0x21 0x17 へ切替でキャッシュ自動無効化
        recorder.sessions.removeAll()
        fixture.prefRepo.storedPreferences[fixture.vehicle.id] = [
            CanonicalMetricPreference(
                vehicleID: fixture.vehicle.id,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                preferredRequest: legacyATF,
                updatedAt: baseDate.addingTimeInterval(100)
            )
        ]
        let afterPref = try await fixture.useCase.execute(
            vehicleID: fixture.vehicle.id,
            accountIdentifier: Self.account,
            cachedSessions: afterRevision.cachedSessions
        )
        XCTAssertEqual(Set(recorder.sessions), [fixture.sessionID])
        let legacySelected = try XCTUnwrap(afterPref.snapshot.drivetrain.atfTemperature)
        XCTAssertEqual(legacySelected.maxTemperatureCelsius, 80.0, accuracy: 0.01)
        XCTAssertEqual(legacySelected.evidence.usedPIDs.first?.request, legacyATF)
        XCTAssertEqual(legacySelected.evidence.usedPIDs.first?.hexCode, "21/17")
        let legacyPres = DrivetrainAnalysisPresentation.build(from: afterPref.snapshot, vehicleProfile: fixture.vehicle)
        XCTAssertEqual(
            legacyPres.atfTemperatureSection.inspector?.pidItems.first?.masterSourceKey,
            "analysis.inspector.source.bundled"
        )

        // 3. 空観測キャッシュへ新規 canonicalMetricKey 定義追加時にもキャッシュ自動無効化
        try await verifyNewDefinitionInvalidatesEmptyObservedCache(
            fixture: fixture,
            currentCache: afterPref.cachedSessions,
            recorder: recorder
        )
    }

    /// 採用元設定リポジトリの取得失敗時は安全に空辞書へフォールバックし、読込全体を止めないことを検証します。
    ///
    /// 責務: `loadMetricPreferences` のエラー耐性と標準優先フォールバックを確認します。
    func testMetricPreferenceRepositoryErrorFallbacksSafely() async throws {
        let fixture = try makeFixture()
        enum PrefError: Error { case readFailed }
        fixture.prefRepo.error = PrefError.readFailed

        let output = try await fixture.useCase.execute(
            vehicleID: fixture.vehicle.id,
            accountIdentifier: Self.account
        )
        XCTAssertTrue(output.metricPreferences.isEmpty)
        XCTAssertEqual(output.snapshot.drivetrain.atfTemperature?.evidence.usedPIDs.first?.request, extendedATF)
    }

    /// 空観測セッションキャッシュに対しても新規定義追加でキャッシュが無効化されることを検証します。
    ///
    /// 責務: `observedRequests.union(requiredRequests)` による新規追加検知を確認します。
    private func verifyNewDefinitionInvalidatesEmptyObservedCache(
        fixture: TestFixture,
        currentCache: [ConnectionSessionID: AnalysisCachedSession],
        recorder: FetchRecorder
    ) async throws {
        let emptySession = makeSession(vehicle: fixture.vehicle, offset: 300)
        try fixture.sessionRepo.save(emptySession)
        let seeded = try await fixture.useCase.execute(
            vehicleID: fixture.vehicle.id,
            accountIdentifier: Self.account,
            cachedSessions: currentCache
        )
        XCTAssertEqual(seeded.cachedSessions[emptySession.id]?.observedPIDRequests, [])
        recorder.sessions.removeAll()

        let addedOdometer = OBDPIDDefinition(
            service: 0x22,
            pid: 0x10E5,
            header: 0x7E0,
            vehicleModelCode: "ZD8",
            canonicalMetricKey: CanonicalMetricKey.odometer.rawValue,
            nameKey: "obd.pid.22.10E5.name",
            requiredByteCount: 2,
            formula: "A*256+B",
            unit: "km",
            minimumValue: 0,
            maximumValue: 999_999,
            masterSource: .cloudkitPublic,
            sourceURI: "test://odo",
            revision: 1
        )
        fixture.defRepo.definitionsList.append(addedOdometer)
        _ = try await fixture.useCase.execute(
            vehicleID: fixture.vehicle.id,
            accountIdentifier: Self.account,
            cachedSessions: seeded.cachedSessions
        )
        XCTAssertTrue(recorder.sessions.contains(emptySession.id))
    }

    private struct TestFixture {
        let vehicle: VehicleProfile
        let sessionID: ConnectionSessionID
        let sessionRepo: MutableConnectionSessionRepositoryFake
        let rawRepo: ScriptedSessionLogRawRepository
        let defRepo: MutableDefinitionRepositoryFake
        let prefRepo: MutableMetricPreferenceRepositoryFake
        let useCase: LoadAnalysisWorkspaceDataUseCase
    }

    private func makeFixture() throws -> TestFixture {
        let vehicle = VehicleProfile(
            vin: "JF1ZD8CACHE000001",
            name: "BRZ ZD8",
            modelYear: 2023,
            modelCode: "ZD8"
        )
        let vehicleRepo = AnalysisWorkspaceVehicleRepositoryFake()
        vehicleRepo.vehiclesByAccount[Self.account] = [vehicle]
        let sessionRepo = MutableConnectionSessionRepositoryFake()
        let session = makeSession(vehicle: vehicle, offset: 100)
        try sessionRepo.save(session)

        let rawRepo = ScriptedSessionLogRawRepository()
        rawRepo.entriesBySession[session.id] = [
            makeEntry(seq: 1, offset: 101, request: OBDPIDRequest(service: 0x01, pid: 0x0D), payload: [0x3C]),
            makeEntry(seq: 2, offset: 102, request: OBDPIDRequest(service: 0x01, pid: 0x0C), payload: [0x17, 0x70]),
            makeEntry(seq: 3, offset: 103, request: legacyATF, payload: [0x78]),
            makeEntry(seq: 4, offset: 104, request: extendedATF, payload: [0x8C]),
            makeEntry(seq: 5, offset: 105, request: experimentalPID, payload: [0x2A])
        ]
        let defRepo = MutableDefinitionRepositoryFake(definitionsList: makeBaseDefinitions(atfFormula: "A-40", atfRevision: 1))
        let prefRepo = MutableMetricPreferenceRepositoryFake()
        let capRepo = AnalysisCapabilityRepositoryFake()
        capRepo.capabilitiesByVehicleID[vehicle.id] = [
            VehiclePIDCapability(vehicleID: vehicle.id, request: extendedATF, isCollectionEnabled: true, discoveredAt: baseDate)
        ]

        let useCase = LoadAnalysisWorkspaceDataUseCase(
            vehicleRepository: vehicleRepo,
            sessionRepository: sessionRepo,
            rawLogRepository: rawRepo,
            definitionRepository: defRepo,
            capabilityRepository: capRepo,
            metricPreferenceRepository: prefRepo,
            environmentRepository: AnalysisEnvironmentRepositoryFake(),
            locationRepository: AnalysisLocationRepositoryFake(),
            maintenanceReadPort: AnalysisMaintenanceReadPortFake(),
            roadRegulationPort: AnalysisRoadRegulationSummaryPortFake(),
            now: { [baseDate] in baseDate.addingTimeInterval(500) }
        )
        return TestFixture(
            vehicle: vehicle,
            sessionID: session.id,
            sessionRepo: sessionRepo,
            rawRepo: rawRepo,
            defRepo: defRepo,
            prefRepo: prefRepo,
            useCase: useCase
        )
    }

    private func makeBaseDefinitions(atfFormula: String, atfRevision: Int) -> [OBDPIDDefinition] {
        [
            OBDPIDDefinition(
                service: 0x01, pid: 0x0C, nameKey: "obd.pid.01.0C.name",
                requiredByteCount: 2, formula: "((A*256)+B)/4", unit: "rpm",
                minimumValue: 0, maximumValue: 16_383.75, sourceURI: "test://rpm", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x01, pid: 0x0D, nameKey: "obd.pid.01.0D.name",
                requiredByteCount: 1, formula: "A", unit: "km/h",
                minimumValue: 0, maximumValue: 255, sourceURI: "test://spd", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x21, pid: 0x17, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                nameKey: "obd.pid.21.17.name", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, masterSource: .bundled, sourceURI: "test://legacy", revision: 1
            ),
            OBDPIDDefinition(
                service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                nameKey: "obd.pid.22.10D2.name", requiredByteCount: 1, formula: atfFormula, unit: "°C",
                minimumValue: -40, maximumValue: 215, verificationStatus: .verified,
                masterSource: .cloudkitPublic, sourceURI: "test://ext", revision: atfRevision
            ),
            OBDPIDDefinition(
                service: 0x22, pid: 0x1099, header: 0x7B0, vehicleModelCode: "ZD8",
                nameKey: "obd.pid.22.1099.name", requiredByteCount: 1, formula: "A", unit: "raw",
                minimumValue: nil, maximumValue: nil, verificationStatus: .experimental,
                masterSource: .cloudkitPublic, sourceURI: "test://exp", revision: 1
            )
        ]
    }

    private func makeSession(vehicle: VehicleProfile, offset: TimeInterval) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: Self.account,
            startedAt: baseDate.addingTimeInterval(offset),
            vehicle: ConnectionSessionVehicle(profile: vehicle)
        )
        session.endedAt = baseDate.addingTimeInterval(offset + 20)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 5,
            byteCount: 256,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        return session
    }

    private func makeEntry(seq: Int64, offset: TimeInterval, request: OBDPIDRequest, payload: [UInt8]) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            batchElapsedNanoseconds: UInt64(seq * 100_000),
            service: request.service,
            pid: request.pid,
            header: request.header,
            payload: payload
        )
    }
}

@MainActor
private final class FetchRecorder {
    var sessions: [ConnectionSessionID] = []
}

private final class MutableDefinitionRepositoryFake: OBDPIDDefinitionRepository, @unchecked Sendable {
    var definitionsList: [OBDPIDDefinition]
    init(definitionsList: [OBDPIDDefinition]) { self.definitionsList = definitionsList }
    func definitions() throws -> [OBDPIDDefinition] { definitionsList }
    func upsert(_ definition: OBDPIDDefinition) throws {}
    func definition(service: UInt8, pid: UInt16, header: UInt16?) throws -> OBDPIDDefinition? {
        definitionsList.first { $0.service == service && $0.pid == pid && $0.header == header }
    }
}

@MainActor
private final class MutableMetricPreferenceRepositoryFake: VehiclePIDMetricPreferenceRepository {
    var storedPreferences: [VehicleID: [CanonicalMetricPreference]] = [:]
    var error: Error?

    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference] {
        if let error { throw error }
        return storedPreferences[vehicleID] ?? []
    }
    func savePreference(_ preference: CanonicalMetricPreference) throws {}
    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws {}
    func deletePreferences(for vehicleID: VehicleID) throws {}
}
