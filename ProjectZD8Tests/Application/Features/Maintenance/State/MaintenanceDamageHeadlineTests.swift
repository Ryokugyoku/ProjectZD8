import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 損傷の記録の見出し(`MaintenanceRecordHeadline` の損傷の2項目)を検証します。
final class MaintenanceDamageHeadlineTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func headline(_ record: MaintenanceRecord) -> MaintenanceRecordHeadline {
        MaintenanceRecordHeadline.make(record: record, catalog: F.catalog())
    }

    /// 種類と場所のキーを、場所の順に返します。
    ///
    /// 責務: キーの形 `maintenance.damage.kind.<snake_case>`・`maintenance.damage.location.<snake_case>` と順序を確認します。
    func testKindAndLocationKeys() {
        let record = F.damageRecord(at: F.date(2025, 1, 1), locations: [.rightRearDoor, .frontBumper, .wheels], kind: .stoneChip)

        let result = headline(record)

        XCTAssertEqual(result.damageKindLocalizationKey, "maintenance.damage.kind.stone_chip")
        XCTAssertEqual(result.damageLocationLocalizationKeys, [
            "maintenance.damage.location.right_rear_door",
            "maintenance.damage.location.front_bumper",
            "maintenance.damage.location.wheels"
        ])
        XCTAssertNil(result.customTitle)
    }

    /// 種類が nil なら種類のキーも nil で、場所のキーは返します。
    ///
    /// 責務: 種類なしの見出しを確認します。
    func testNilKindGivesNilKey() {
        let result = headline(F.damageRecord(at: F.date(2025, 1, 1), locations: [.roof], kind: nil))

        XCTAssertNil(result.damageKindLocalizationKey)
        XCTAssertEqual(result.damageLocationLocalizationKeys, ["maintenance.damage.location.roof"])
    }

    /// 手入力の表題がある時は、表題だけを返し、損傷のキーは返しません。
    ///
    /// 責務: 手入力の表題が優先されることを確認します。
    func testCustomTitleWinsOverDamageKeys() {
        var record = F.damageRecord(at: F.date(2025, 1, 1), locations: [.hood], kind: .dent)
        record.title = "駐車場の傷"
        record.isTitleCustomized = true

        let result = headline(record)

        XCTAssertEqual(result.customTitle, "駐車場の傷")
        XCTAssertNil(result.damageKindLocalizationKey)
        XCTAssertTrue(result.damageLocationLocalizationKeys.isEmpty)
    }

    /// 通常の記録では、損傷の2項目は nil と空です。
    ///
    /// 責務: 通常の記録の見出しに損傷のキーが混ざらないことを確認します。
    func testNormalRecordHasNoDamageKeys() {
        let result = headline(F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)]))

        XCTAssertNil(result.damageKindLocalizationKey)
        XCTAssertTrue(result.damageLocationLocalizationKeys.isEmpty)
        XCTAssertEqual(result.partLocalizationKey, "part.engine.lubrication.engine_oil")
    }
}
