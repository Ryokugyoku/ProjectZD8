import Foundation
import XCTest
@testable import ZD8Domain
import ZD8DomainTestSupport

/// 締結グループの段階締め指定・締め付け順と、記録の `overhaulStageChecks` の符号化・復号を検証します。
final class MaintenanceFastenerGroupCodableTests: XCTestCase {
    private typealias Fixtures = MaintenanceLegacyJSONFixtures

    /// 1本の締結証跡を持つ、新しい項目が既定値の記録を作ります。
    private func makeBaseRecord() -> MaintenanceRecord {
        let evidence = FastenerInstallationEvidence(position: "A1", torqueNewtonMeters: 30, tool: "Wrench")
        let group = MaintenanceFastenerGroup(name: "Head", expectedCount: 10, removedCount: 9, installations: [evidence])
        return MaintenanceRecord(vehicleID: VehicleID(), title: "Overhaul", fastenerGroups: [group])
    }

    /// 記録を符号化し、JSONオブジェクトへ変換します。
    private func object(of record: MaintenanceRecord) throws -> [String: Any] {
        let data = try JSONEncoder().encode(record)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// JSONオブジェクトから、指定したキーを記録の最上位と締結グループの両方で取り除いて復号します。
    private func decode(_ object: [String: Any], removing keys: [String]) throws -> MaintenanceRecord {
        var copy = object
        keys.forEach { copy.removeValue(forKey: $0) }
        var groups = try XCTUnwrap(copy["fastenerGroups"] as? [[String: Any]])
        for index in groups.indices { keys.forEach { groups[index].removeValue(forKey: $0) } }
        copy["fastenerGroups"] = groups
        let data = try JSONSerialization.data(withJSONObject: copy)
        return try JSONDecoder().decode(MaintenanceRecord.self, from: data)
    }

    /// 段階1の形(新しい3項目のキーがない)の記録を読むと、新しい項目は既定値になります。
    ///
    /// 責務: `specifiedSteps`・`tighteningOrder`・`overhaulStageChecks` が欠けていても復号でき、既存の項目が保たれることを確認します。
    func testStageOneShapedRecordDecodesWithDefaults() throws {
        let record = makeBaseRecord()
        let json = try object(of: record)

        let restored = try decode(json, removing: ["specifiedSteps", "tighteningOrder", "overhaulStageChecks"])

        XCTAssertEqual(restored, record)
        XCTAssertEqual(restored.fastenerGroups[0].specifiedSteps, [])
        XCTAssertEqual(restored.fastenerGroups[0].tighteningOrder, "")
        XCTAssertEqual(restored.overhaulStageChecks, [])
        XCTAssertEqual(restored.fastenerGroups[0].installations.map(\.position), ["A1"])
    }

    /// 旧形式(`schemaVersion` なし)の記録を変換して読むと、新しい項目は既定値になります。
    ///
    /// 責務: 旧形式の締結グループ付き記録で、段階締め・締め付け順・段階チェックが空になることを確認します。
    func testLegacyRecordConvertsWithDefaults() throws {
        let json = Fixtures.recordJSON(kind: "heavy", fastenerGroups: [Fixtures.fastenerGroupJSON])

        let record = try Fixtures.convert(json)

        let group = try XCTUnwrap(record.fastenerGroups.first)
        XCTAssertEqual(group.specifiedSteps, [])
        XCTAssertEqual(group.tighteningOrder, "")
        XCTAssertEqual(group.expectedCount, 10)
        XCTAssertEqual(record.overhaulStageChecks, [])
    }

    /// 旧形式のJSONを直接 `MaintenanceRecord` として読んでも、新しい項目は既定値です。
    ///
    /// 責務: 版番号のない入口でも `overhaulStageChecks` が空であることを確認します。
    func testLegacyJSONDecodesDirectlyWithDefaults() throws {
        let json = Fixtures.recordJSON(kind: "heavy", fastenerGroups: [Fixtures.fastenerGroupJSON])

        let record = try JSONDecoder().decode(MaintenanceRecord.self, from: Fixtures.data(json))

        XCTAssertEqual(record.overhaulStageChecks, [])
        XCTAssertEqual(record.fastenerGroups.first?.specifiedSteps, [])
        XCTAssertEqual(record.fastenerGroups.first?.tighteningOrder, "")
    }

    /// 全部入りの記録は、符号化と復号で変わりません。
    ///
    /// 責務: 段階締め2種・締め付け順・段階チェックを含む往復を確認します。
    func testFullRecordRoundTrips() throws {
        var record = makeBaseRecord()
        record.fastenerGroups[0].specifiedSteps = [.torque(newtonMeters: 20), .angle(degrees: 90), .torque(newtonMeters: 65.5)]
        record.fastenerGroups[0].tighteningOrder = "中央から外へ、対角に"
        record.overhaulStageChecks = [
            MaintenanceOverhaulStageCheck(stage: .disassembly, completedAt: Date(timeIntervalSinceReferenceDate: 1_000)),
            MaintenanceOverhaulStageCheck(stage: .assembly, completedAt: Date(timeIntervalSinceReferenceDate: 2_000))
        ]

        let restored = try JSONDecoder().decode(MaintenanceRecord.self, from: JSONEncoder().encode(record))

        XCTAssertEqual(restored, record)
        XCTAssertEqual(restored.fastenerGroups[0].specifiedSteps.count, 3)
        XCTAssertEqual(restored.overhaulStageChecks.map(\.stage), [.disassembly, .assembly])
    }

    /// 段階締めの2種は、それぞれ符号化と復号で変わりません。
    ///
    /// 責務: `torque` と `angle` の往復で値が保たれ、互いに区別されることを確認します。
    func testTighteningStepsRoundTrip() throws {
        let steps: [MaintenanceTighteningStep] = [.torque(newtonMeters: 42.5), .angle(degrees: 180)]

        for step in steps {
            let restored = try JSONDecoder().decode(MaintenanceTighteningStep.self, from: JSONEncoder().encode(step))
            XCTAssertEqual(restored, step)
        }
        XCTAssertNotEqual(steps[0], steps[1])
        XCTAssertNotEqual(MaintenanceTighteningStep.torque(newtonMeters: 90), .angle(degrees: 90))
    }

    /// 段階チェックが空の記録は、`overhaulStageChecks` キーを書きません。
    ///
    /// 責務: 空配列を書き出さない(旧版との互換を保つ)ことを確認します。
    func testEmptyStageChecksAreNotEncoded() throws {
        let json = try object(of: makeBaseRecord())

        XCTAssertFalse(json.keys.contains("overhaulStageChecks"))
        XCTAssertEqual(json["schemaVersion"] as? Int, 2)
    }

    /// 段階チェックがある記録は、`overhaulStageChecks` キーを書きます。
    ///
    /// 責務: 値がある時は書き出されることを確認します。
    func testNonEmptyStageChecksAreEncoded() throws {
        var record = makeBaseRecord()
        record.overhaulStageChecks = [MaintenanceOverhaulStageCheck(stage: .measurement, completedAt: Date(timeIntervalSinceReferenceDate: 5))]

        let json = try object(of: record)

        let checks = try XCTUnwrap(json["overhaulStageChecks"] as? [[String: Any]])
        XCTAssertEqual(checks.count, 1)
    }

    /// 段階チェックの記録の型は `MaintenanceOverhaulStage.allCases` の順と raw value が決まっています。
    ///
    /// 責務: 5段階の順序と snake_case の raw value を確認します。
    func testOverhaulStageOrderAndRawValues() {
        XCTAssertEqual(MaintenanceOverhaulStage.allCases, [.disassembly, .measurement, .partReplacement, .assembly, .startupCheck])
        XCTAssertEqual(
            MaintenanceOverhaulStage.allCases.map(\.rawValue),
            ["disassembly", "measurement", "part_replacement", "assembly", "startup_check"]
        )
    }

    /// 段階チェックは、符号化と復号で変わりません。
    ///
    /// 責務: 全5段階の往復で段階と完了日時が保たれることを確認します。
    func testStageCheckRoundTripsForEveryStage() throws {
        for (index, stage) in MaintenanceOverhaulStage.allCases.enumerated() {
            let check = MaintenanceOverhaulStageCheck(stage: stage, completedAt: Date(timeIntervalSinceReferenceDate: Double(index) * 100))

            let restored = try JSONDecoder().decode(MaintenanceOverhaulStageCheck.self, from: JSONEncoder().encode(check))

            XCTAssertEqual(restored, check)
        }
    }
}
