import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceRecordHeadline` の見出し部品の選び方を検証します。
final class MaintenanceRecordHeadlineTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func headline(_ record: MaintenanceRecord) -> MaintenanceRecordHeadline {
        MaintenanceRecordHeadline.make(record: record, catalog: F.catalog())
    }

    /// 手入力の表題は `customTitle` だけを入れます。
    ///
    /// 責務: 手入力の表題が明細より優先され、他の項目が空になることを確認します。
    func testCustomTitleWinsOverItems() {
        var record = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil), F.item(F.pads)])
        record.title = "冬支度"
        record.isTitleCustomized = true

        let result = headline(record)

        XCTAssertEqual(result.customTitle, "冬支度")
        XCTAssertNil(result.partLocalizationKey)
        XCTAssertNil(result.customPartName)
        XCTAssertNil(result.workTypeLocalizationKey)
        XCTAssertEqual(result.additionalItemCount, 0)
    }

    /// 部品ありの明細は部品と作業の型のキーを返します。
    ///
    /// 責務: 1件だけの記録で残り件数が 0 であることを確認します。
    func testSingleItemWithPart() {
        let result = headline(F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil, .inspection)]))

        XCTAssertNil(result.customTitle)
        XCTAssertEqual(result.partLocalizationKey, "part.engine.lubrication.engine_oil")
        XCTAssertNil(result.customPartName)
        XCTAssertEqual(result.workTypeLocalizationKey, "maintenance.work_type.inspection")
        XCTAssertEqual(result.additionalItemCount, 0)
    }

    /// 部品なしの明細は `customPartName` を返します。
    ///
    /// 責務: 自由記録の見出しを確認します。
    func testItemWithoutPartUsesCustomPartName() {
        let item = F.item(nil, .partReplacement, customPartName: "自作ステー")

        let result = headline(F.record(at: F.date(2025, 1, 1), items: [item]))

        XCTAssertNil(result.partLocalizationKey)
        XCTAssertEqual(result.customPartName, "自作ステー")
        XCTAssertEqual(result.workTypeLocalizationKey, "maintenance.work_type.part_replacement")
    }

    /// 最初の明細を使い、残りの明細数を数えます。
    ///
    /// 責務: 複数明細の見出しと残り件数を確認します。
    func testAdditionalItemCountCountsRemainingItems() {
        let record = F.record(at: F.date(2025, 1, 1), items: [F.item(F.pads), F.item(F.oil), F.item(F.tires)])

        let result = headline(record)

        XCTAssertEqual(result.partLocalizationKey, "part.brakes.friction.brake_pads")
        XCTAssertEqual(result.additionalItemCount, 2)
    }

    /// 明細がなければすべて nil と 0 です。
    ///
    /// 責務: 空の記録の見出しを確認します。
    func testRecordWithoutItemsHasEmptyHeadline() {
        let result = headline(F.record(at: F.date(2025, 1, 1), items: []))

        XCTAssertNil(result.customTitle)
        XCTAssertNil(result.partLocalizationKey)
        XCTAssertNil(result.customPartName)
        XCTAssertNil(result.workTypeLocalizationKey)
        XCTAssertEqual(result.additionalItemCount, 0)
    }
}
