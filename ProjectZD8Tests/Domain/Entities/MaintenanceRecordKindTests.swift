import XCTest
@testable import ProjectZD8

/// 整備記録の重さ(派生値 `kind`)を検証します。
final class MaintenanceRecordKindTests: XCTestCase {
    /// 明細のない記録は軽整備です。
    ///
    /// 責務: 明細も締結記録もない場合の既定を確認します。
    func testRecordWithoutWorkItemsIsLight() {
        XCTAssertEqual(makeRecord(items: []).kind, .light)
    }

    /// ユニット載せ替えを含む記録は重整備です。
    ///
    /// 責務: 軽い型と混在していても重い型が1件あれば重整備になることを確認します。
    func testRecordContainingUnitSwapIsHeavy() {
        let items = [MaintenanceWorkItem(workType: .inspection), MaintenanceWorkItem(workType: .unitSwap)]
        XCTAssertEqual(makeRecord(items: items).kind, .heavy)
    }

    /// オーバーホールを含む記録は重整備です。
    ///
    /// 責務: `overhaul` 単独の明細で重整備になることを確認します。
    func testRecordContainingOverhaulIsHeavy() {
        XCTAssertEqual(makeRecord(items: [MaintenanceWorkItem(workType: .overhaul)]).kind, .heavy)
    }

    /// 重くない5種の型だけの記録は軽整備です。
    ///
    /// 責務: 重い型を含まない全5種を1件ずつ並べた記録が軽整備であることを確認します。
    func testRecordWithOnlyNonHeavyTypesIsLight() {
        let types: [MaintenanceWorkType] = [.periodicReplacement, .inspection, .partReplacement, .installation, .troubleshooting]
        let items = types.map { MaintenanceWorkItem(workType: $0) }
        XCTAssertEqual(makeRecord(items: items).kind, .light)
    }

    /// 締結グループがある記録は、明細が軽くても重整備です。
    ///
    /// 責務: `fastenerGroups` が空でない場合の重整備判定を確認します。
    func testRecordWithFastenerGroupsIsHeavy() {
        let record = makeRecord(
            items: [MaintenanceWorkItem(workType: .inspection)],
            fastenerGroups: [MaintenanceFastenerGroup(name: "Head")]
        )
        XCTAssertEqual(record.kind, .heavy)
    }

    /// 明細がなくても締結グループがあれば重整備です。
    ///
    /// 責務: 明細なしと締結グループありの組み合わせを確認します。
    func testRecordWithoutItemsButWithFastenerGroupsIsHeavy() {
        let record = makeRecord(items: [], fastenerGroups: [MaintenanceFastenerGroup(name: "Head")])
        XCTAssertEqual(record.kind, .heavy)
    }

    /// 重さは明細を書き換えると追従する派生値です。
    ///
    /// 責務: 保存項目ではなく、明細の変更で `kind` が変わることを確認します。
    func testKindFollowsWorkItemChanges() {
        var record = makeRecord(items: [MaintenanceWorkItem(workType: .inspection)])
        XCTAssertEqual(record.kind, .light)

        record.workItems.append(MaintenanceWorkItem(workType: .overhaul))

        XCTAssertEqual(record.kind, .heavy)
    }

    /// 検証用の記録を作ります。
    ///
    /// 責務: 明細と締結グループだけを指定した記録を返します。
    private func makeRecord(items: [MaintenanceWorkItem], fastenerGroups: [MaintenanceFastenerGroup] = []) -> MaintenanceRecord {
        MaintenanceRecord(vehicleID: VehicleID(), title: "Kind", workItems: items, fastenerGroups: fastenerGroups)
    }
}
