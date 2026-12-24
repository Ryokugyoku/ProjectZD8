import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// GRDB 拡張 PID 定義・プローブ状態・Public DB 同期状態・複合キー能力・Unavailable 代替を検証します。
@MainActor
final class GRDBExtendedPIDAndProbeRepositoriesTests: XCTestCase {
    private let vehicleA = VehicleID(rawValue: UUID(uuidString: "A0000000-0000-0000-0000-000000000001")!)
    private let vehicleB = VehicleID(rawValue: UUID(uuidString: "B0000000-0000-0000-0000-000000000002")!)

    /// `GRDBVehiclePIDProbeStateRepository` の保存・復元・車両不一致拒否・一括削除を検証します。
    ///
    /// 責務: 16bit `pid` と `header` を含むプローブ結果の永続化往復と `deleteProbeState` のカスケード削除を確認します。
    func testProbeStateRepositoryRoundTripValidationAndDeletion() throws {
        let queue = try DatabaseQueue()
        let repo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 1_000)
        let state = VehiclePIDProbeState(
            vehicleID: vehicleA,
            vehicleModelCode: "ZD8",
            probedMasterRevision: 3,
            modelYear: 2024,
            probedAt: now
        )
        let outcomes = [
            VehiclePIDProbeOutcome(
                vehicleID: vehicleA,
                request: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
                outcomeKind: .supported,
                probedRevision: 3,
                probedAt: now
            ),
            VehiclePIDProbeOutcome(
                vehicleID: vehicleA,
                request: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3),
                outcomeKind: .noData,
                probedRevision: 3,
                probedAt: now
            )
        ]

        try repo.saveProbeResult(state: state, outcomes: outcomes)
        XCTAssertEqual(try repo.probeState(for: vehicleA), state)
        let restoredOutcomes = try repo.probeOutcomes(for: vehicleA)
        XCTAssertEqual(restoredOutcomes.map(\.request), [
            OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
            OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        ])
        XCTAssertEqual(restoredOutcomes.map(\.outcomeKind), [.supported, .noData])

        let mismatched = VehiclePIDProbeOutcome(
            vehicleID: vehicleB,
            request: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
            outcomeKind: .supported,
            probedRevision: 3,
            probedAt: now
        )
        XCTAssertThrowsError(try repo.saveProbeResult(state: state, outcomes: [mismatched]))

        try repo.deleteProbeState(for: vehicleA)
        XCTAssertNil(try repo.probeState(for: vehicleA))
        XCTAssertEqual(try repo.probeOutcomes(for: vehicleA), [])
    }

    /// `GRDBVehiclePIDCapabilityRepository.deleteCapabilities` がプローブ状態と確定結果も一括削除することを検証します。
    ///
    /// 責務: 複合主キー `(service, pid, header)` の独立更新および同一トランザクションでのプローブ履歴削除を確認します。
    func testCapabilityHeaderKeySeparationAndCascadeDeletionWithProbeState() throws {
        let queue = try DatabaseQueue()
        let capRepo = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let probeRepo = try GRDBVehiclePIDProbeStateRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 2_000)

        let req7A2 = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7A2)
        let req7A3 = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7A3)
        try capRepo.insertInitial([
            VehiclePIDCapability(vehicleID: vehicleA, request: req7A2, isCollectionEnabled: true, discoveredAt: now),
            VehiclePIDCapability(vehicleID: vehicleA, request: req7A3, isCollectionEnabled: true, discoveredAt: now)
        ], for: vehicleA)
        try capRepo.setCollectionEnabled(false, for: req7A2, vehicleID: vehicleA)

        let updated = try capRepo.capabilities(for: vehicleA)
        XCTAssertEqual(updated.first { $0.id.request == req7A2 }?.isCollectionEnabled, false)
        XCTAssertEqual(updated.first { $0.id.request == req7A3 }?.isCollectionEnabled, true)

        try probeRepo.saveProbeResult(
            state: VehiclePIDProbeState(
                vehicleID: vehicleA,
                vehicleModelCode: "ZD8",
                probedMasterRevision: 2,
                modelYear: nil,
                probedAt: now
            ),
            outcomes: [VehiclePIDProbeOutcome(vehicleID: vehicleA, request: req7A2, outcomeKind: .supported, probedRevision: 2, probedAt: now)]
        )
        try probeRepo.saveProbeResult(
            state: VehiclePIDProbeState(
                vehicleID: vehicleB,
                vehicleModelCode: "ZD8",
                probedMasterRevision: 2,
                modelYear: nil,
                probedAt: now
            ),
            outcomes: [VehiclePIDProbeOutcome(vehicleID: vehicleB, request: req7A2, outcomeKind: .supported, probedRevision: 2, probedAt: now)]
        )

        try capRepo.deleteCapabilities(for: [vehicleA])
        XCTAssertEqual(try capRepo.capabilities(for: vehicleA), [])
        XCTAssertNil(try probeRepo.probeState(for: vehicleA))
        XCTAssertEqual(try probeRepo.probeOutcomes(for: vehicleA), [])
        XCTAssertNotNil(try probeRepo.probeState(for: vehicleB))
    }

    /// `GRDBPublicPIDMasterSyncStateRepository` の正規化保存・未登録 `nil`・不正型式拒否を検証します。
    ///
    /// 責務: 小文字・空白付き型式コードの正規化永続化と不正キー拒否を確認します。
    func testPublicPIDMasterSyncStateRepositoryRoundTripAndValidation() throws {
        let queue = try DatabaseQueue()
        let repo = try GRDBPublicPIDMasterSyncStateRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 3_000)

        XCTAssertNil(try repo.syncState(for: "ZD8"))
        XCTAssertNil(try repo.syncState(for: "INVALID!"))

        let input = PublicPIDMasterSyncState(
            vehicleModelCode: " zd8 ",
            lastSyncedRevision: 4,
            lastSyncedAt: now,
            lastAttemptedAt: now,
            retryAfterUntil: now.addingTimeInterval(60),
            lastErrorCode: "ck_7"
        )
        try repo.upsertSyncState(input)
        let restored = try XCTUnwrap(repo.syncState(for: "ZD8"))
        XCTAssertEqual(restored.vehicleModelCode, "ZD8")
        XCTAssertEqual(restored.lastSyncedRevision, 4)
        XCTAssertEqual(restored.lastErrorCode, "ck_7")

        let invalid = PublicPIDMasterSyncState(vehicleModelCode: "BAD!", lastSyncedRevision: 1)
        XCTAssertThrowsError(try repo.upsertSyncState(invalid))
    }

    /// `GRDBOBDPIDDefinitionRepository` の `activeDefinitions`・型式別検索・ヘッダー分離・改訂保護を検証します。
    ///
    /// 責務: `isDeprecated` 除外、`modelCode` フィルタ、同一DID・異ヘッダー共存、一括 `upsertAll` を確認します。
    func testOBDPIDDefinitionRepositoryExtendedQueriesAndHeaderIsolation() throws {
        let repo = try GRDBOBDPIDDefinitionRepository(databaseQueue: DatabaseQueue())
        let def7B0 = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8,
            vehicleModelCode: "ZD8", canonicalMetricKey: "steering_angle",
            nameKey: "pid.zd8.1029", requiredByteCount: 2, formula: "s16(A, B)",
            unit: "deg", minimumValue: -720, maximumValue: 720,
            sourceURI: "projectzd8://test", revision: 2
        )
        let def7A3 = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7A3, responseHeader: 0x7AB,
            vehicleModelCode: "ZN8", nameKey: "pid.zn8.1029",
            requiredByteCount: 2, formula: "u16(A, B)", unit: "u",
            minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: 1
        )
        let deprecated = OBDPIDDefinition(
            service: 0x21, pid: 0x02, header: 0x7E0, vehicleModelCode: "ZD8",
            nameKey: "pid.zd8.old", requiredByteCount: 1, formula: "A", unit: "km",
            minimumValue: nil, maximumValue: nil, isDeprecated: true,
            sourceURI: "projectzd8://test", revision: 2
        )

        try repo.upsertAll([def7B0, def7A3, deprecated])
        XCTAssertEqual(try repo.definitions().count, 3)
        XCTAssertEqual(try repo.activeDefinitions().count, 2)
        XCTAssertEqual(try repo.activeDefinitions(forVehicleModelCode: " zd8 "), [def7B0])
        XCTAssertEqual(try repo.activeDefinitions(forVehicleModelCode: "INVALID!"), [])
        XCTAssertEqual(try repo.definition(service: 0x22, pid: 0x1029, header: 0x7B0), def7B0)
        XCTAssertEqual(try repo.definition(service: 0x22, pid: 0x1029, header: 0x7A3), def7A3)
        XCTAssertNil(try repo.definition(service: 0x22, pid: 0x1029, header: nil))
    }

    /// `Unavailable*` 代替リポジトリ群がすべて明示的に失敗し、空結果や成功へ潰さないことを検証します。
    ///
    /// 責務: DB準備不可時の代替実装が契約通りにエラーを送出することを確認します。
    func testUnavailableRepositoriesThrowExplicitErrors() {
        let defRepo = UnavailableOBDPIDDefinitionRepository()
        let sampleDef = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, vehicleModelCode: "ZD8",
            nameKey: "pid.test", requiredByteCount: 2, formula: "A", unit: "u",
            minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: 1
        )
        XCTAssertThrowsError(try defRepo.definitions())
        XCTAssertThrowsError(try defRepo.activeDefinitions())
        XCTAssertThrowsError(try defRepo.activeDefinitions(forVehicleModelCode: "ZD8"))
        XCTAssertThrowsError(try defRepo.upsert(sampleDef))
        XCTAssertThrowsError(try defRepo.upsertAll([]))
        XCTAssertThrowsError(try defRepo.definition(service: 0x22, pid: 0x1029, header: 0x7B0))

        let probeRepo = UnavailableVehiclePIDProbeStateRepository()
        XCTAssertThrowsError(try probeRepo.probeState(for: vehicleA))
        XCTAssertThrowsError(try probeRepo.probeOutcomes(for: vehicleA))
        XCTAssertThrowsError(
            try probeRepo.saveProbeResult(
                state: VehiclePIDProbeState(
                    vehicleID: vehicleA,
                    vehicleModelCode: "ZD8",
                    probedMasterRevision: 1,
                    modelYear: nil,
                    probedAt: Date()
                ),
                outcomes: []
            )
        )
        XCTAssertThrowsError(try probeRepo.deleteProbeState(for: vehicleA))

        let syncRepo = UnavailablePublicPIDMasterSyncStateRepository()
        XCTAssertThrowsError(try syncRepo.syncState(for: "ZD8"))
        XCTAssertThrowsError(try syncRepo.upsertSyncState(PublicPIDMasterSyncState(vehicleModelCode: "ZD8")))
    }
}
