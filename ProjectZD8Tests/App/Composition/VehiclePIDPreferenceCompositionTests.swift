import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehiclePIDPreferenceComposition` の DB 依存リポジトリ生成・終端変換・再プローブポート組立を検証します。
@MainActor
final class VehiclePIDPreferenceCompositionTests: XCTestCase {
    private struct OpenFailure: Error {}

    /// 開ける共有製品 DB では `GRDBVehiclePIDMetricPreferenceRepository`、開けない場合は利用不能代替を返すことを検証します。
    ///
    /// 責務: 正常時の永続化動作と、DB 準備失敗時に空データへ潰さず `UnavailableVehiclePIDMetricPreferenceRepository` を返すことを確認します。
    func testMakeMetricPreferenceRepositorySwitchesBetweenGRDBAndUnavailable() throws {
        let queue = try DatabaseQueue()
        let openableDB = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let repo = VehiclePIDPreferenceComposition.makeMetricPreferenceRepository(database: openableDB)
        XCTAssertTrue(repo is GRDBVehiclePIDMetricPreferenceRepository)

        let vehicleID = VehicleID()
        let pref = CanonicalMetricPreference(
            vehicleID: vehicleID,
            canonicalMetricKey: "atf_temperature",
            preferredRequest: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3),
            updatedAt: Date(timeIntervalSince1970: 500)
        )
        try repo.savePreference(pref)
        XCTAssertEqual(try repo.preferences(for: vehicleID), [pref])

        let failingDB = ApplicationDatabaseConnection(openDatabaseQueue: { throw OpenFailure() })
        let unavailable = VehiclePIDPreferenceComposition.makeMetricPreferenceRepository(database: failingDB)
        XCTAssertTrue(unavailable is UnavailableVehiclePIDMetricPreferenceRepository)
        XCTAssertThrowsError(try unavailable.preferences(for: vehicleID))
    }

    /// 既定アダプター設定の未設定・デモ・実機各種が `OBDConnectionEndpoint` へ正しく変換されることを検証します。
    ///
    /// 責務: `resolvePreferredAdapterEndpoint` と `endpoint(from:)` が transport・識別子・表示名を保って終端を返すことを確認します。
    func testResolvePreferredAdapterEndpointCoversEmptyDemoAndConfiguredAdapters() {
        let suiteName = "VehiclePIDPreferenceCompositionTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = UserDefaultsDefaultAdapterPreferenceStore(defaults: defaults)

        XCTAssertNil(VehiclePIDPreferenceComposition.resolvePreferredAdapterEndpoint(preferencePort: store))

        let demoCandidate = DemoOBDAdapter.usbCandidates[0]
        let demoPref = DefaultAdapterPreference(adapter: demoCandidate)
        store.save(demoPref)
        let resolvedDemo = VehiclePIDPreferenceComposition.resolvePreferredAdapterEndpoint(preferencePort: store)
        XCTAssertEqual(resolvedDemo?.transport, .serial)
        XCTAssertEqual(resolvedDemo?.systemIdentifier, demoCandidate.systemIdentifier)
        XCTAssertEqual(resolvedDemo?.displayName, demoCandidate.displayName)
        XCTAssertTrue(resolvedDemo.map(DemoOBDAdapter.matches) ?? false)

        let blePref = DefaultAdapterPreference(
            adapterID: "ble-adapter-1",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "OBDLink CX",
            systemIdentifier: "11111111-2222-3333-4444-555555555555"
        )
        store.save(blePref)
        let resolvedBLE = VehiclePIDPreferenceComposition.resolvePreferredAdapterEndpoint(preferencePort: store)
        XCTAssertEqual(
            resolvedBLE,
            OBDConnectionEndpoint(
                transport: .bluetoothLowEnergy,
                systemIdentifier: "11111111-2222-3333-4444-555555555555",
                displayName: "OBDLink CX"
            )
        )
        XCTAssertEqual(VehiclePIDPreferenceComposition.endpoint(from: blePref), resolvedBLE)
    }

    /// `makeReprobePort` がプローブ状態 DB と `endSession()` を統合し、成功・記録中・未接続境界を制御することを検証します。
    ///
    /// 責務: 共通ファクトリが DB・ユースケース・アダプター・終端終了を正しく結線していることを確認します。
    func testMakeReprobePortIntegratesProbeStateDatabaseAndGuards() async throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeStateRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = CompositionReprobeTelemetryFake()
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", modelYear: 2024, modelCode: "ZD8")
        let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.test", displayName: "Test")

        let port = VehiclePIDPreferenceComposition.makeReprobePort(
            database: database,
            pidCapabilityRepository: capRepo,
            pidDefinitionRepository: defRepo,
            telemetry: telemetry,
            resolveEndpoint: { endpoint }
        )
        let capabilities = try await port.reprobe(for: vehicle)
        XCTAssertEqual(capabilities.map(\.id.request), [OBDPIDRequest(service: 0x01, pid: 0x0C)])
        XCTAssertEqual(telemetry.endSessionCount, 1)
        XCTAssertNotNil(try probeStateRepo.probeState(for: vehicle.id))

        let activePort = VehiclePIDPreferenceComposition.makeReprobePort(
            database: database,
            pidCapabilityRepository: capRepo,
            pidDefinitionRepository: defRepo,
            telemetry: telemetry,
            resolveEndpoint: { endpoint },
            isConnectionActive: { true }
        )
        do {
            _ = try await activePort.reprobe(for: vehicle)
            XCTFail("記録中は recordingActive が送出されるべきです")
        } catch let error as VehiclePIDReprobeError {
            XCTAssertEqual(error, .recordingActive)
        }
        XCTAssertEqual(telemetry.endSessionCount, 1)

        let disconnectedPort = VehiclePIDPreferenceComposition.makeReprobePort(
            database: database,
            pidCapabilityRepository: capRepo,
            pidDefinitionRepository: defRepo,
            telemetry: telemetry,
            resolveEndpoint: { nil },
            isConnectionActive: { false }
        )
        do {
            _ = try await disconnectedPort.reprobe(for: vehicle)
            XCTFail("未接続時は notConnected が送出されるべきです")
        } catch let error as VehiclePIDReprobeError {
            XCTAssertEqual(error, .notConnected)
        }
    }

    #if os(macOS)
    /// `makeMacOSReprobePort` がアクティブガード付きの再プローブポートを生成することを検証します。
    ///
    /// 責務: macOS 固有の再プローブポートが `isConnectionActive` クロージャを正しく評価して `.recordingActive` を返すことを確認します。
    func testMakeMacOSReprobePortEnforcesConnectionActiveGuard() async throws {
        let queue = try DatabaseQueue()
        let database = ApplicationDatabaseConnection(openDatabaseQueue: { queue })
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", modelYear: 2024, modelCode: "ZD8")

        let port = VehiclePIDPreferenceComposition.makeMacOSReprobePort(
            database: database,
            pidCapabilityRepository: capRepo,
            pidDefinitionRepository: defRepo,
            isConnectionActive: { true }
        )

        do {
            _ = try await port.reprobe(for: vehicle)
            XCTFail("recordingActive が送出されるべきです")
        } catch let error as VehiclePIDReprobeError {
            XCTAssertEqual(error, .recordingActive)
        }
    }
    #endif
}

private final class CompositionReprobeTelemetryFake: OBDPIDTelemetryPort, @unchecked Sendable {
    private let lock = NSLock()
    private var endCalls = 0

    var endSessionCount: Int {
        lock.withLock { endCalls }
    }

    func read(
        _ requests: [OBDPIDRequest],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequest: [UInt8]] {
        let pid00 = OBDPIDRequest(service: 0x01, pid: 0x00)
        if requests.contains(pid00) {
            return [pid00: [0x00, 0x10, 0x00, 0x00]]
        }
        return [:]
    }

    func endSession() async {
        lock.withLock { endCalls += 1 }
    }
}
