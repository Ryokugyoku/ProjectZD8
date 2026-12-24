import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LoadVehiclePIDCapabilitiesUseCase` の初回プローブ状態遷移・安全弁・早期打切り・再発防止を検証します。
@MainActor
final class LoadVehiclePIDCapabilitiesExtendedProbeTests: XCTestCase {
    private let vehicleID = VehicleID(rawValue: UUID(uuidString: "C0000000-0000-0000-0000-000000000001")!)
    private let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/test", displayName: "Test")

    /// 初回プローブ後の 2 回目接続で不要通信を完全スキップし、新規改訂追加時だけ差分プローブすることを検証します。
    ///
    /// 責務: 条件 A〜D 全 false 時の通信 0 回スキップ、および `architect H-1` の改訂更新時再プローブを確認します。
    func testSkipsProbingWhenSatisfiedAndReprobesUpdatedCandidateRevision() async throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ExtendedProbeTelemetryFake()
        let clockDate = Date(timeIntervalSince1970: 1_000)

        let stdCap = VehiclePIDCapability(
            vehicleID: vehicleID,
            request: OBDPIDRequest(service: 0x01, pid: 0x0C),
            isCollectionEnabled: true,
            discoveredAt: clockDate
        )
        try capRepo.insertInitial([stdCap], for: vehicleID)

        let steeringRev1 = makeZD8Def(pid: 0x1029, header: 0x7B0, revision: 1)
        let atfRev1 = makeZD8Def(pid: 0x10D2, header: 0x7A3, revision: 1)
        try defRepo.upsertAll([steeringRev1, atfRev1])

        telemetry.specificOutcomes = [
            steeringRev1.request: .responded([0x00, 0x10]),
            atfRev1.request: .negativeResponse(.requestOutOfRange)
        ]

        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo,
            telemetry: telemetry,
            definitionRepository: defRepo,
            probeStateRepository: probeRepo,
            now: { clockDate }
        )

        // 1回目（条件A: 未プローブ）→ 2件プローブされ steering のみ Capability 登録、atf は unsupportedNRC31 で確定
        let first = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(first.map(\.id.request), [stdCap.id.request, steeringRev1.request])
        XCTAssertEqual(telemetry.probedBatches.count, 1)

        // 2回目（条件A〜Dすべてfalse）→ プローブ完全スキップ（通信0回）
        _ = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(telemetry.probedBatches.count, 1)

        // H-1: atf が revision 2 に更新されれば、既存 outcome の probedRevision(1) < 2 のため再プローブ対象になる
        let atfRev2 = makeZD8Def(pid: 0x10D2, header: 0x7A3, revision: 2)
        try defRepo.upsert(atfRev2)
        telemetry.specificOutcomes[atfRev2.request] = .responded([0x50])
        let third = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(telemetry.probedBatches.count, 2)
        XCTAssertEqual(telemetry.probedBatches[1].map(\.request), [atfRev2.request])
        XCTAssertTrue(third.contains { $0.id.request == atfRev2.request })
    }

    /// `NO DATA` 安全弁と 2 回目以降の軽量生存確認（IG-OFF 保護 vs MT 車 AT DID 確定）を検証します。
    ///
    /// 責務: `code-reviewer M-1`（全件 NO DATA 時生存確認あり→永続確定、IG-OFF 応答なし→未確定持ち越し）を確認します。
    func testNoDataSafetyValveAndLivenessCheck() async throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ExtendedProbeTelemetryFake()

        try capRepo.insertInitial([
            VehiclePIDCapability(vehicleID: vehicleID, request: OBDPIDRequest(service: 0x01, pid: 0x0C), isCollectionEnabled: true, discoveredAt: Date())
        ], for: vehicleID)
        let atf = makeZD8Def(pid: 0x10D2, header: 0x7A3, revision: 2)
        try defRepo.upsert(atf)

        // 1回目: atf が NO DATA、生存確認 01 0C も無応答（IG-OFF相当）→ outcome は確定保存せず次回再試行可
        telemetry.specificOutcomes = [atf.request: .noData]
        telemetry.standardObservations = [OBDPIDRequest(service: 0x01, pid: 0x0C): .timedOut]

        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo,
            telemetry: telemetry,
            definitionRepository: defRepo,
            probeStateRepository: probeRepo
        )
        _ = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(try probeRepo.probeOutcomes(for: vehicleID), [])
        XCTAssertEqual(telemetry.standardQueriedBatches.count, 1)

        // 2回目: atf が NO DATA、生存確認 01 0C は正応答（MT車でAT未搭載相当）→ .noData 確定保存し3回目スキップ
        telemetry.standardObservations = [OBDPIDRequest(service: 0x01, pid: 0x0C): .responded([0x10, 0x00])]
        _ = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        let outcomes = try probeRepo.probeOutcomes(for: vehicleID)
        XCTAssertEqual(outcomes.map(\.outcomeKind), [.noData])

        let beforeThird = telemetry.probedBatches.count
        _ = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(telemetry.probedBatches.count, beforeThird)
    }

    /// 条件 C（`modelYear` / `modelCode` 変更）時の再プローブと、同一 ECU 連続 3 回タイムアウト・15 秒上限打切りを検証します。
    ///
    /// 責務: 属性変更による旧 outcome 削除と、1ECU 連続タイムアウトでも他 ECU 候補は継続プローブされること、時間超過で打ち切ることを確認します。
    func testModelYearChangeReprobesAndECUContinuousTimeoutIsolationAndDurationCap() async throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ExtendedProbeTelemetryFake()

        try capRepo.insertInitial([
            VehiclePIDCapability(vehicleID: vehicleID, request: OBDPIDRequest(service: 0x01, pid: 0x0C), isCollectionEnabled: true, discoveredAt: Date())
        ], for: vehicleID)

        let ecuA = (0..<4).map { makeZD8Def(pid: UInt16(0x1000 + $0), header: 0x7A2, revision: 1) }
        let ecuB = makeZD8Def(pid: 0x1029, header: 0x7B0, revision: 1)
        try defRepo.upsertAll(ecuA + [ecuB])

        // ecuA は毎回タイムアウトして 3 回目で 4 件目 (0x1003) がスキップされ、ecuB へ進んで正応答
        var transmittedRequests: [OBDPIDRequest] = []
        telemetry.batchHandler = { batch in
            var result: [OBDPIDSpecificTransportObservation] = []
            for def in batch {
                transmittedRequests.append(def.request)
                if def.header == 0x7A2 {
                    result.append(.init(request: def.request, outcome: .timedOut))
                    return result
                }
                result.append(.init(request: def.request, outcome: .responded([0x00, 0x10])))
            }
            return result
        }

        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo,
            telemetry: telemetry,
            definitionRepository: defRepo,
            probeStateRepository: probeRepo
        )
        let caps = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2023, endpoint: endpoint)
        XCTAssertTrue(caps.contains { $0.id.request == ecuB.request })
        XCTAssertFalse(transmittedRequests.contains(ecuA[3].request))
        XCTAssertEqual(telemetry.probedBatches.count, 4)
        XCTAssertEqual(telemetry.probedBatches.last?.map(\.request), [ecuB.request])
        // タイムアウトは未確定なので outcomes には ecuB のみ確定記録
        XCTAssertEqual(try probeRepo.probeOutcomes(for: vehicleID).map(\.request), [ecuB.request])

        // 条件C: modelYear 変更時は旧プローブ状態を消して再プローブ（ただし時間上限 0 秒で即打ち切り境界も確認）
        let expiredClock = SteppingMonotonicClock(stepNanoseconds: 20_000_000_000)
        let expiredUseCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo,
            telemetry: telemetry,
            definitionRepository: defRepo,
            probeStateRepository: probeRepo,
            maxProbeDurationSeconds: 15,
            clock: expiredClock
        )
        let batchesBefore = telemetry.probedBatches.count
        _ = try await expiredUseCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(telemetry.probedBatches.count, batchesBefore)
        XCTAssertEqual(try probeRepo.probeState(for: vehicleID)?.modelYear, 2024)
    }

    /// H-2: `vinPrefix` 接頭辞一致・不一致・未設定車両境界と `transmissionType`（`.at`/`.mt` 全件許可）の絞り込みを検証します。
    ///
    /// 責務: `VehiclePIDProbePlanner` による VIN 接頭辞の大小文字/空白正規化一致・不一致除外・`vinPrefix == nil` 許容および AT/MT 候補維持を確認します。
    func testVINPrefixAndTransmissionTypeFiltering() async throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ExtendedProbeTelemetryFake()

        try capRepo.insertInitial([
            VehiclePIDCapability(vehicleID: vehicleID, request: OBDPIDRequest(service: 0x01, pid: 0x0C), isCollectionEnabled: true, discoveredAt: Date())
        ], for: vehicleID)

        let matchedAT = makeZD8Def(pid: 0x10D2, header: 0x7A3, revision: 1, transmissionType: .at, vinPrefix: " jf1zd8a ")
        let matchedMT = makeZD8Def(pid: 0x1029, header: 0x7B0, revision: 1, transmissionType: .mt, vinPrefix: "JF1ZD8")
        let mismatchedVIN = makeZD8Def(pid: 0x10E5, header: 0x7A2, revision: 1, transmissionType: .any, vinPrefix: "JF1ZN8")
        try defRepo.upsertAll([matchedAT, matchedMT, mismatchedVIN])
        telemetry.specificOutcomes = [
            matchedAT.request: .responded([0x50]),
            matchedMT.request: .responded([0x00, 0x10]),
            mismatchedVIN.request: .responded([0x00, 0x20])
        ]

        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo, telemetry: telemetry,
            definitionRepository: defRepo, probeStateRepository: probeRepo
        )
        let capsWithVIN = try await useCase.execute(
            vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024,
            vinPrefix: "jf1zd8a11p9000001", endpoint: endpoint
        )
        XCTAssertEqual(Set(telemetry.probedBatches[0].map(\.request)), [matchedAT.request, matchedMT.request])
        XCTAssertFalse(capsWithVIN.contains { $0.id.request == mismatchedVIN.request })

        // 車両側 vinPrefix == nil の場合は定義側 vinPrefix 制約付き候補もプローブ対象に含むこと
        let secondVehicle = VehicleID(rawValue: UUID(uuidString: "C0000000-0000-0000-0000-000000000002")!)
        try capRepo.insertInitial([
            VehiclePIDCapability(vehicleID: secondVehicle, request: OBDPIDRequest(service: 0x01, pid: 0x0C), isCollectionEnabled: true, discoveredAt: Date())
        ], for: secondVehicle)
        _ = try await useCase.execute(vehicleID: secondVehicle, vehicleModelCode: "ZD8", modelYear: 2024, vinPrefix: nil, endpoint: endpoint)
        XCTAssertEqual(telemetry.probedBatches[1].count, 3)
    }

    /// M-3: 標準未収集・専用既登録時の `mergeDiscovered`、プローブ中の `.transportFailure`/`.cancelled` 早期中断、および生存確認エラー境界を検証します。
    ///
    /// 責務: `isAbortedOutcome` による残ECUスキップ、未確定非保存、および生存確認の `CancellationError` 再送出を確認します。
    func testAbortsEarlyOnTransportFailureCancellationAndMergesWithExistingSpecific() async throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let probeRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let telemetry = ExtendedProbeTelemetryFake()

        let existingSpecific = VehiclePIDCapability(
            vehicleID: vehicleID,
            request: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
            isCollectionEnabled: true,
            discoveredAt: Date()
        )
        try capRepo.insertInitial([existingSpecific], for: vehicleID)
        // 01 00 応答ビットマップ: PID 01..20 で 0x0C (bit 12 -> 0x00100000) のみ対応
        telemetry.standardReadMap = [OBDPIDRequest(service: 0x01, pid: 0x00): [0x00, 0x10, 0x00, 0x00]]

        let candA = makeZD8Def(pid: 0x10D2, header: 0x7A3, revision: 1)
        let candB = makeZD8Def(pid: 0x10E5, header: 0x7A2, revision: 1)
        try defRepo.upsertAll([candA, candB])
        telemetry.batchHandler = { batch in
            // 1件目で transportFailure を返し早期中断させる
            [OBDPIDSpecificTransportObservation(request: batch[0].request, outcome: .transportFailure)]
        }

        let useCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo, telemetry: telemetry,
            definitionRepository: defRepo, probeStateRepository: probeRepo
        )
        let merged = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertTrue(merged.contains { $0.id.request == OBDPIDRequest(service: 0x01, pid: 0x0C) })
        XCTAssertTrue(merged.contains { $0.id.request == existingSpecific.id.request })
        XCTAssertEqual(telemetry.probedBatches.count, 1)
        XCTAssertEqual(try probeRepo.probeOutcomes(for: vehicleID), [])

        // cancelled でも早期中断・未確定非保存となること、および生存確認で CancellationError が伝播すること
        telemetry.batchHandler = { batch in
            [OBDPIDSpecificTransportObservation(request: batch[0].request, outcome: .cancelled)]
        }
        _ = try await useCase.execute(vehicleID: vehicleID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
        XCTAssertEqual(try probeRepo.probeOutcomes(for: vehicleID), [])

        telemetry.batchHandler = nil
        telemetry.specificOutcomes = [candA.request: .noData, candB.request: .noData]
        telemetry.standardObservationError = CancellationError()
        let secondID = VehicleID(rawValue: UUID(uuidString: "C0000000-0000-0000-0000-000000000003")!)
        try capRepo.insertInitial([
            VehiclePIDCapability(vehicleID: secondID, request: OBDPIDRequest(service: 0x01, pid: 0x0C), isCollectionEnabled: true, discoveredAt: Date())
        ], for: secondID)
        let livenessUseCase = LoadVehiclePIDCapabilitiesUseCase(
            repository: capRepo, telemetry: telemetry,
            definitionRepository: defRepo, probeStateRepository: probeRepo
        )
        // 標準PID事前登録済みの secondID では didDiscoverStandardInSession == false のため生存確認が走り CancellationError を再送出する
        do {
            _ = try await livenessUseCase.execute(vehicleID: secondID, vehicleModelCode: "ZD8", modelYear: 2024, endpoint: endpoint)
            XCTFail("生存確認中の CancellationError は再送出されるべきです")
        } catch is CancellationError {
            XCTAssertEqual(try probeRepo.probeOutcomes(for: secondID), [])
        }
    }

    private func makeZD8Def(
        pid: UInt16,
        header: UInt16,
        revision: Int,
        transmissionType: OBDPIDTransmissionFilter = .any,
        vinPrefix: String? = nil
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22, pid: pid, header: header, responseHeader: header + 8,
            vehicleModelCode: "ZD8", transmissionType: transmissionType, vinPrefix: vinPrefix,
            nameKey: "pid.\(pid)", requiredByteCount: 2, formula: "s16(A, B)", unit: "u",
            minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: revision
        )
    }
}

@MainActor
private final class ExtendedProbeTelemetryFake: OBDPIDTelemetryPort {
    var specificOutcomes: [OBDPIDRequest: OBDPIDSpecificTransportOutcome] = [:]
    var standardReadMap: [OBDPIDRequest: [UInt8]] = [:]
    var standardObservations: [OBDPIDRequest: OBDPIDRequestTransportOutcome] = [:]
    var standardObservationError: (any Error)?
    var batchHandler: (([OBDPIDDefinition]) -> [OBDPIDSpecificTransportObservation])?
    private(set) var probedBatches: [[OBDPIDDefinition]] = []
    private(set) var standardQueriedBatches: [[OBDPIDRequest]] = []

    func read(_ requests: [OBDPIDRequest], using endpoint: OBDConnectionEndpoint) async throws -> [OBDPIDRequest: [UInt8]] {
        var result: [OBDPIDRequest: [UInt8]] = [:]
        for req in requests {
            if let bytes = standardReadMap[req] { result[req] = bytes }
        }
        return result
    }

    func readObservations(
        _ requests: [OBDPIDRequest],
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [OBDPIDRequestTransportObservation] {
        standardQueriedBatches.append(requests)
        if let standardObservationError { throw standardObservationError }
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

private final class SteppingMonotonicClock: MonotonicClockPort, @unchecked Sendable {
    private var current: UInt64 = 1_000_000_000
    private let stepNanoseconds: UInt64

    init(stepNanoseconds: UInt64) {
        self.stepNanoseconds = stepNanoseconds
    }

    func nowNanoseconds() -> UInt64 {
        let value = current
        current += stepNanoseconds
        return value
    }

    func sleep(nanoseconds: UInt64) async throws {}
}
