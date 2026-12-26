import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ReadMajorOBDPIDsUseCase`・`PrepareLiveTelemetryAcquisitionUseCase`・`OBDPIDSingleRequestReader`・`LiveTelemetrySamplePresentationSupport` の拡張仕様を検証します。
@MainActor
final class ReadMajorOBDPIDsExtendedTests: XCTestCase {
    /// `code-reviewer H-1` 再発防止：複数車種・廃止・重複 `request` が混在しても対象型式/年式一致かつ重複なしになることを検証します。
    ///
    /// 責務: `isDeprecated` 除外、`canonicalMetricKey` 標準優先フォールバック、`vehicleModelCode`/`modelYear` スコープ一致、`.verified` 優先一意化を確認します。
    func testFiltersByVehicleScopeExcludesDeprecatedAndDeduplicatesByRequest() throws {
        let vehicleID = VehicleID()
        let stdOdo = makeDef(service: 0x01, pid: 0xA6, header: nil, modelCode: nil, canonicalKey: "odometer", revision: 1)
        let zd8Odo = makeDef(service: 0x22, pid: 0x10E5, header: 0x7A2, modelCode: "ZD8", canonicalKey: "odometer", revision: 2)
        let zd8Steering = makeDef(service: 0x22, pid: 0x1029, header: 0x7B0, modelCode: "ZD8", canonicalKey: "steering_angle", revision: 2)
        let zn8Steering = makeDef(service: 0x22, pid: 0x1029, header: 0x7B0, modelCode: "ZN8", canonicalKey: "steering_angle", revision: 5)
        let oldYearOnly = makeDef(service: 0x22, pid: 0x10D2, header: 0x7A3, modelCode: "ZD8", modelYearTo: 2021, revision: 3)
        let futureYearOnly = makeDef(service: 0x22, pid: 0x10D3, header: 0x7A3, modelCode: "ZD8", modelYearFrom: 2025, revision: 3)
        let exactFromYear = makeDef(service: 0x22, pid: 0x10D4, header: 0x7A3, modelCode: "ZD8", modelYearFrom: 2024, revision: 3)
        let experimentalSameReq = makeDef(
            service: 0x22, pid: 0x1233, header: 0x7A2, modelCode: "ZD8",
            priority: 99, verificationStatus: .experimental, revision: 9
        )
        let verifiedLowPrio = makeDef(
            service: 0x22, pid: 0x1233, header: 0x7A2, modelCode: "ZD8",
            priority: 1, verificationStatus: .verified, revision: 1
        )
        let verifiedHighPrio = makeDef(
            service: 0x22, pid: 0x1233, header: 0x7A2, modelCode: "ZD8",
            priority: 10, verificationStatus: .verified, revision: 2
        )
        let deprecated = makeDef(
            service: 0x21, pid: 0x02, header: 0x7E0, modelCode: "ZD8",
            isDeprecated: true, revision: 2
        )

        let allDefs = [
            stdOdo, zd8Odo, zd8Steering, zn8Steering, oldYearOnly, futureYearOnly,
            exactFromYear, experimentalSameReq, verifiedLowPrio, verifiedHighPrio, deprecated
        ]
        let caps = allDefs.map {
            VehiclePIDCapability(vehicleID: vehicleID, request: $0.request, isCollectionEnabled: true, discoveredAt: Date())
        }
        let useCase = ReadMajorOBDPIDsUseCase(
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: allDefs),
            telemetry: ScriptedOBDPIDTelemetryFake()
        )

        let resolved = try useCase.loadDefinitions(for: caps, vehicleModelCode: "ZD8", modelYear: 2024)
        XCTAssertEqual(resolved.map(\.request), [stdOdo.request, zd8Steering.request, exactFromYear.request, verifiedHighPrio.request])
        XCTAssertEqual(resolved.last?.verificationStatus, .verified)
        XCTAssertEqual(resolved.last?.revision, 2)

        // modelCode 未指定時は車種専用定義をすべて除外
        let stdOnly = try useCase.loadDefinitions(for: caps, vehicleModelCode: nil, modelYear: nil)
        XCTAssertEqual(stdOnly.map(\.request), [stdOdo.request])
    }

    /// `OBDPIDSingleRequestReader` が拡張定義の NRC / NO DATA / タイムアウト / 取消を正確に分類することを検証します。
    ///
    /// 責務: `readVehicleSpecificObservations` の結果が `.unsupported` / `.unclassifiedResponse` / `.timedOut` / `.transportFailure` / `.responded` へ写像されることを確認します。
    func testSingleRequestReaderClassifiesVehicleSpecificObservations() async {
        let def = makeDef(service: 0x22, pid: 0x1029, header: 0x7B0, modelCode: "ZD8")
        let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/test", displayName: "Test")
        let telemetry = SingleReaderTelemetryFake()
        let reader = OBDPIDSingleRequestReader(telemetry: telemetry)

        telemetry.nextOutcome = .responded([0x00, 0x10])
        let res1 = await reader.read(def, using: endpoint)
        XCTAssertEqual(res1, .responded([0x00, 0x10]))

        telemetry.nextOutcome = .negativeResponse(.requestOutOfRange)
        let res2 = await reader.read(def, using: endpoint)
        XCTAssertEqual(res2, .unsupported)

        telemetry.nextOutcome = .negativeResponse(.conditionsNotCorrect)
        let res3 = await reader.read(def, using: endpoint)
        XCTAssertEqual(res3, .unclassifiedResponse)

        telemetry.nextOutcome = .noData
        let res4 = await reader.read(def, using: endpoint)
        XCTAssertEqual(res4, .unclassifiedResponse)

        telemetry.nextOutcome = .timedOut
        let res5 = await reader.read(def, using: endpoint)
        XCTAssertEqual(res5, .timedOut)

        telemetry.nextOutcome = .transportFailure
        let res6 = await reader.read(def, using: endpoint)
        XCTAssertEqual(res6, .transportFailure)

        telemetry.nextOutcome = .cancelled
        let res7 = await reader.read(def, using: endpoint)
        XCTAssertEqual(res7, .cancelled)
    }

    /// `LiveTelemetrySamplePresentationSupport.distanceObservation` が `canonicalMetricKey == "odometer"` 優先順を適用することを検証します。
    ///
    /// 責務: 車種専用オドメーター（`22 10E5`）> 標準 `01 A6` > `01 31` の優先抽出を確認します。
    func testDistanceObservationPrefersCanonicalOdometerHierarchy() {
        let now = Date()
        let s31 = OBDPIDSample(
            request: OBDPIDRequest(service: 0x01, pid: 0x31),
            nameKey: "pid.31", value: 100, unit: "km", observedAt: now
        )
        let sA6 = OBDPIDSample(
            request: OBDPIDRequest(service: 0x01, pid: 0xA6),
            nameKey: "pid.a6", value: 500, unit: "km", canonicalMetricKey: "odometer", observedAt: now
        )
        let s22Odo = OBDPIDSample(
            request: OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2),
            nameKey: "pid.10e5", value: 600, unit: "km",
            vehicleModelCode: "ZD8", canonicalMetricKey: "odometer", observedAt: now
        )

        let from22 = LiveTelemetrySamplePresentationSupport.distanceObservation(from: [s31, sA6, s22Odo])
        XCTAssertEqual(from22?.source, .vehicleSpecificOdometer)
        XCTAssertEqual(from22?.kilometers, 600)
        XCTAssertEqual(from22?.vehicleModelCode, "ZD8")

        let fromA6 = LiveTelemetrySamplePresentationSupport.distanceObservation(from: [s31, sA6])
        XCTAssertEqual(fromA6?.source, .odometer)
        XCTAssertEqual(fromA6?.kilometers, 500)
    }

    /// `metricPreferenceRepository` による手動採用元選択と `collectsExperimentalPIDs: true` 指定時の `.experimental` PID 収集を検証します。
    ///
    /// 責務: `CanonicalMetricPreference` 設定時は標準より車種専用を優先採用し、未設定/無効時は標準フォールバックすること、
    /// および `collectsExperimentalPIDs: true` 指定時に `.experimental` PID が収集対象へ含まれることを確認します。
    func testAppliesManualMetricPreferenceAndKeepsExperimentalCollected() throws {
        let vehicleID = VehicleID()
        let stdOdo = makeDef(service: 0x01, pid: 0xA6, header: nil, modelCode: nil, canonicalKey: "odometer", revision: 1)
        let zd8Odo = makeDef(service: 0x22, pid: 0x10E5, header: 0x7A2, modelCode: "ZD8", canonicalKey: "odometer", revision: 2)
        let experimental = makeDef(
            service: 0x22, pid: 0x10CB, header: 0x7A3, modelCode: "ZD8",
            verificationStatus: .experimental, revision: 2
        )
        let allDefs = [stdOdo, zd8Odo, experimental]
        let caps = allDefs.map {
            VehiclePIDCapability(vehicleID: vehicleID, request: $0.request, isCollectionEnabled: true, discoveredAt: Date())
        }
        let prefRepo = StubMetricPreferenceRepository(preferences: [
            CanonicalMetricPreference(
                vehicleID: vehicleID,
                canonicalMetricKey: "odometer",
                preferredRequest: zd8Odo.request,
                updatedAt: Date(timeIntervalSince1970: 100)
            )
        ])
        let useCase = ReadMajorOBDPIDsUseCase(
            definitionRepository: StubOBDPIDDefinitionRepository(definitions: allDefs),
            telemetry: ScriptedOBDPIDTelemetryFake(),
            metricPreferenceRepository: prefRepo
        )

        let preferred = try useCase.loadDefinitions(for: caps, vehicleModelCode: "ZD8", modelYear: 2024, collectsExperimentalPIDs: true)
        XCTAssertEqual(preferred.map(\.request), [zd8Odo.request, experimental.request])

        // 採用元を収集無効にしたら標準PIDへフォールバックし、experimentalは依然残る
        let disabledCaps = [
            VehiclePIDCapability(vehicleID: vehicleID, request: stdOdo.request, isCollectionEnabled: true, discoveredAt: Date()),
            VehiclePIDCapability(vehicleID: vehicleID, request: zd8Odo.request, isCollectionEnabled: false, discoveredAt: Date()),
            VehiclePIDCapability(vehicleID: vehicleID, request: experimental.request, isCollectionEnabled: true, discoveredAt: Date())
        ]
        let fallback = try useCase.loadDefinitions(for: disabledCaps, vehicleModelCode: "ZD8", modelYear: 2024, collectsExperimentalPIDs: true)
        XCTAssertEqual(fallback.map(\.request), [stdOdo.request, experimental.request])
    }

    private func makeDef(
        service: UInt8,
        pid: UInt16,
        header: UInt16?,
        modelCode: String?,
        canonicalKey: String? = nil,
        modelYearFrom: Int? = nil,
        modelYearTo: Int? = nil,
        priority: Int = 1,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        revision: Int = 1
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service, pid: pid, header: header, vehicleModelCode: modelCode,
            canonicalMetricKey: canonicalKey, modelYearFrom: modelYearFrom, modelYearTo: modelYearTo,
            nameKey: "pid.\(service).\(pid)", requiredByteCount: 2, formula: "A",
            unit: "u", minimumValue: nil, maximumValue: nil,
            priority: priority, verificationStatus: verificationStatus, isDeprecated: isDeprecated,
            sourceURI: "projectzd8://test", revision: revision
        )
    }
}

@MainActor
private final class SingleReaderTelemetryFake: OBDPIDTelemetryPort {
    var nextOutcome: OBDPIDSpecificTransportOutcome = .noData

    func read(_ requests: [OBDPIDRequest], using endpoint: OBDConnectionEndpoint) async throws -> [OBDPIDRequest: [UInt8]] { [:] }

    func readVehicleSpecificObservations(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDSpecificTransportObservation] {
        definitions.map { OBDPIDSpecificTransportObservation(request: $0.request, outcome: nextOutcome) }
    }
}

@MainActor
private final class StubMetricPreferenceRepository: VehiclePIDMetricPreferenceRepository {
    private var stored: [CanonicalMetricPreference]

    init(preferences: [CanonicalMetricPreference]) {
        self.stored = preferences
    }

    func preferences(for vehicleID: VehicleID) throws -> [CanonicalMetricPreference] {
        stored.filter { $0.typedVehicleID == vehicleID }
    }

    func savePreference(_ preference: CanonicalMetricPreference) throws {
        stored.removeAll { $0.vehicleID == preference.vehicleID && $0.canonicalMetricKey == preference.canonicalMetricKey }
        stored.append(preference)
    }

    func deletePreference(for canonicalMetricKey: String, vehicleID: VehicleID) throws {
        stored.removeAll { $0.typedVehicleID == vehicleID && $0.canonicalMetricKey == canonicalMetricKey }
    }

    func deletePreferences(for vehicleID: VehicleID) throws {
        stored.removeAll { $0.typedVehicleID == vehicleID }
    }
}
