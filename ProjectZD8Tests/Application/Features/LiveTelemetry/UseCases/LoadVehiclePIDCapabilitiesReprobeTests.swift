import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LoadVehiclePIDCapabilitiesUseCase.reprobe(...)` の再探索・非破壊マージ・安全弁動作を検証します。
@MainActor
final class LoadVehiclePIDCapabilitiesReprobeTests: XCTestCase {
    private let vehicleID = VehicleID(rawValue: UUID(uuidString: "D0000000-0000-0000-0000-000000000001")!)
    private let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/test", displayName: "Test")

    /// `reprobe` は過去の `noData` 確定結果や同一改訂候補も再送信し、手動収集OFFを保ったまま非破壊マージします。
    ///
    /// 責務: `execute` がスキップする確定済み候補を `reprobe` が再送信して更新し、`isCollectionEnabled == false` を上書きしないことを確認します。
    func testReprobeRetriesNoDataAndSameRevisionWithoutOverwritingDisabledCollection() async throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ReprobeTelemetryFake()
        let fixedDate = Date(timeIntervalSince1970: 2_000)

        let stdCap = VehiclePIDCapability(
            vehicleID: vehicleID,
            request: OBDPIDRequest(service: 0x01, pid: 0x0C),
            isCollectionEnabled: true,
            discoveredAt: fixedDate
        )
        try capRepo.insertInitial([stdCap], for: vehicleID)
        try capRepo.setCollectionEnabled(false, for: stdCap.id.request, vehicleID: vehicleID)

        let steering = makeZD8Def(pid: 0x1029, header: 0x7B0, revision: 2)
        let atf = makeZD8Def(pid: 0x10D2, header: 0x7A3, revision: 2)
        try defRepo.upsertAll([steering, atf])

        telemetry.specificOutcomes = [
            steering.request: .responded([0x00, 0x10]),
            atf.request: .noData
        ]
        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo,
            telemetry: telemetry,
            definitionRepository: defRepo,
            probeStateRepository: probeRepo,
            now: { fixedDate }
        )

        // 初回 execute: steering が supported、atf が noData で確定
        _ = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        try capRepo.setCollectionEnabled(false, for: steering.request, vehicleID: vehicleID)
        XCTAssertEqual(telemetry.probedBatches.count, 1)

        // 2回目 execute は通信をスキップ
        _ = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(telemetry.probedBatches.count, 1)

        // reprobe: 同一改訂・過去 noData 含め全候補再送信。今回 atf が正応答を返す
        telemetry.specificOutcomes[atf.request] = .responded([0x6E])
        let reprobed = try await useCase.reprobe(
            vehicleID: vehicleID,
            vehicleModelCode: "ZD8",
            modelYear: 2024,
            endpoint: endpoint
        )
        XCTAssertEqual(telemetry.probedBatches.count, 2)
        XCTAssertEqual(Set(telemetry.probedBatches[1].map(\.request)), [steering.request, atf.request])

        // 既存の OFF 設定（stdCap と steering）は上書きされず、新規発見の atf のみ ON で追加
        let capByRequest = Dictionary(uniqueKeysWithValues: reprobed.map { ($0.id.request, $0) })
        XCTAssertEqual(capByRequest[stdCap.id.request]?.isCollectionEnabled, false)
        XCTAssertEqual(capByRequest[steering.request]?.isCollectionEnabled, false)
        XCTAssertEqual(capByRequest[atf.request]?.isCollectionEnabled, true)
        let outcomes = try probeRepo.probeOutcomes(for: vehicleID)
        XCTAssertEqual(outcomes.first { $0.request == atf.request }?.outcomeKind, .supported)
    }

    /// `reprobe` でも `NO DATA` 生存確認保護（IG-OFF 時は非対応誤確定を抑止）と ECU 3 連続タイムアウト打切りが機能することを検証します。
    ///
    /// 責務: 既存の安全弁が `reprobe` 経路でも同一基準で動作することを確認します。
    func testReprobeReusesNoDataLivenessCheckAndECUTimeoutBudget() async throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ReprobeTelemetryFake()

        try capRepo.insertInitial([
            VehiclePIDCapability(
                vehicleID: vehicleID,
                request: OBDPIDRequest(service: 0x01, pid: 0x0C),
                isCollectionEnabled: true,
                discoveredAt: Date()
            )
        ], for: vehicleID)
        let ecuA = (0..<4).map { makeZD8Def(pid: UInt16(0x1000 + $0), header: 0x7A2, revision: 1) }
        let ecuB = makeZD8Def(pid: 0x1029, header: 0x7B0, revision: 1)
        try defRepo.upsertAll(ecuA + [ecuB])

        // ecuA は 3 連続タイムアウトで 4 件目をスキップ、ecuB は noData、生存確認 01 0C も無応答（IG-OFF相当）
        var sentRequests: [OBDPIDRequest] = []
        telemetry.batchHandler = { batch in
            for def in batch {
                sentRequests.append(def.request)
                if def.header == 0x7A2 {
                    return [.init(request: def.request, outcome: .timedOut)]
                }
                return [.init(request: def.request, outcome: .noData)]
            }
            return []
        }
        telemetry.standardObservations = [OBDPIDRequest(service: 0x01, pid: 0x0C): .timedOut]

        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo,
            telemetry: telemetry,
            definitionRepository: defRepo,
            probeStateRepository: probeRepo
        )
        _ = try await useCase.reprobe(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertFalse(sentRequests.contains(ecuA[3].request))
        XCTAssertTrue(sentRequests.contains(ecuB.request))
        XCTAssertEqual(telemetry.standardQueriedBatches.count, 1)
        XCTAssertEqual(try probeRepo.probeOutcomes(for: vehicleID), [])
    }

    /// レガシー構成（`probeStateRepository == nil`）でも `reprobe` が全候補を送信し既存 OFF を上書きしないことを検証します。
    ///
    /// 責務: 状態リポジトリ未注入環境での `reprobe` フォールバック動作を確認します。
    func testReprobeWithoutProbeStateRepositoryPreservesDisabledCapabilities() async throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let telemetry = ReprobeTelemetryFake()
        let fixedDate = Date(timeIntervalSince1970: 3_000)

        let steering = makeZD8Def(pid: 0x1029, header: 0x7B0, revision: 2)
        let atf = makeZD8Def(pid: 0x10D2, header: 0x7A3, revision: 2)
        try defRepo.upsertAll([steering, atf])
        try capRepo.insertInitial([
            VehiclePIDCapability(
                vehicleID: vehicleID,
                request: OBDPIDRequest(service: 0x01, pid: 0x0C),
                isCollectionEnabled: true,
                discoveredAt: fixedDate
            ),
            VehiclePIDCapability(
                vehicleID: vehicleID,
                request: steering.request,
                isCollectionEnabled: true,
                discoveredAt: fixedDate
            )
        ], for: vehicleID)
        try capRepo.setCollectionEnabled(false, for: steering.request, vehicleID: vehicleID)

        telemetry.specificOutcomes = [
            steering.request: .responded([0x00, 0x10]),
            atf.request: .responded([0x6E])
        ]
        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo,
            telemetry: telemetry,
            definitionRepository: defRepo,
            probeStateRepository: nil,
            now: { fixedDate }
        )

        let caps = try await useCase.reprobe(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(Set(telemetry.probedBatches[0].map(\.request)), [steering.request, atf.request])
        let capByRequest = Dictionary(uniqueKeysWithValues: caps.map { ($0.id.request, $0) })
        XCTAssertEqual(capByRequest[steering.request]?.isCollectionEnabled, false)
        XCTAssertEqual(capByRequest[atf.request]?.isCollectionEnabled, true)
    }

    private func makeZD8Def(pid: UInt16, header: UInt16, revision: Int) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22, pid: pid, header: header, responseHeader: header + 8,
            vehicleModelCode: "ZD8", nameKey: "pid.\(pid)", requiredByteCount: 2,
            formula: "s16(A, B)", unit: "u", minimumValue: nil, maximumValue: nil,
            sourceURI: "projectzd8://test", revision: revision
        )
    }
}

@MainActor
private final class ReprobeTelemetryFake: OBDPIDTelemetryPort {
    var specificOutcomes: [OBDPIDRequest: OBDPIDSpecificTransportOutcome] = [:]
    var standardObservations: [OBDPIDRequest: OBDPIDRequestTransportOutcome] = [:]
    var batchHandler: (([OBDPIDDefinition]) -> [OBDPIDSpecificTransportObservation])?
    private(set) var probedBatches: [[OBDPIDDefinition]] = []
    private(set) var standardQueriedBatches: [[OBDPIDRequest]] = []

    func read(_ requests: [OBDPIDRequest], using endpoint: OBDConnectionEndpoint) async throws -> [OBDPIDRequest: [UInt8]] { [:] }

    func readObservations(
        _ requests: [OBDPIDRequest],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequestTransportObservation] {
        standardQueriedBatches.append(requests)
        return requests.compactMap { req in
            standardObservations[req].map { OBDPIDRequestTransportObservation(request: req, outcome: $0) }
        }
    }

    func readVehicleSpecificObservations(
        _ definitions: [OBDPIDDefinition],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDSpecificTransportObservation] {
        probedBatches.append(definitions)
        if let batchHandler { return batchHandler(definitions) }
        return definitions.map { def in
            OBDPIDSpecificTransportObservation(
                request: def.request,
                outcome: specificOutcomes[def.request] ?? .noData
            )
        }
    }
}
