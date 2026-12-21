import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenancePartHistory` の部品別履歴の抽出を検証します。
final class MaintenancePartHistoryTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func entries(_ records: [MaintenanceRecord], part: MaintenanceCatalogPartID = F.oil) -> [MaintenancePartHistoryEntry] {
        MaintenancePartHistory.entries(records: records, vehicleID: F.vehicleA, partID: part)
    }

    /// 指定車両・指定部品の明細だけを新しい順に返します。
    ///
    /// 責務: 絞り込みと並び順、および各項目の値を確認します。
    func testFiltersByVehicleAndPartNewestFirst() {
        let values: [MaintenanceFieldID: MaintenanceFieldValue] = [MaintenanceFieldID(rawValue: "viscosity"): .text("0W-20")]
        let older = F.record(at: F.date(2025, 1, 1), odometer: 10_000, items: [F.item(F.oil)])
        let newer = F.record(at: F.date(2025, 3, 1), odometer: 15_000, items: [F.item(F.oil, .inspection, fieldValues: values)])
        let otherPart = F.record(at: F.date(2025, 4, 1), items: [F.item(F.pads)])
        let otherVehicle = F.record(vehicle: F.vehicleB, at: F.date(2025, 5, 1), items: [F.item(F.oil)])

        let result = entries([older, otherVehicle, newer, otherPart])

        XCTAssertEqual(result.map(\.recordID), [newer.id, older.id])
        XCTAssertEqual(result[0].performedAt, F.date(2025, 3, 1))
        XCTAssertEqual(result[0].odometerKilometers, 15_000)
        XCTAssertEqual(result[0].workType, .inspection)
        XCTAssertEqual(result[0].fieldValues, values)
        XCTAssertEqual(result[1].workType, .periodicReplacement)
    }

    /// 削除済みの記録は含めません。
    ///
    /// 責務: 墓石の記録が履歴に出ないことを確認します。
    func testExcludesDeletedRecords() {
        let live = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let deleted = F.record(at: F.date(2025, 2, 1), deleted: true, items: [F.item(F.oil)])

        XCTAssertEqual(entries([deleted, live]).map(\.recordID), [live.id])
    }

    /// 1記録に同じ部品の明細が2件あれば、明細ごとに1件を返します。
    ///
    /// 責務: 明細単位の件数と順序を確認します。
    func testTwoItemsOfSamePartInOneRecordYieldTwoEntries() {
        let record = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil, .inspection), F.item(F.pads), F.item(F.oil, .periodicReplacement)])

        let result = entries([record])

        XCTAssertEqual(result.map(\.recordID), [record.id, record.id])
        XCTAssertEqual(result.map(\.workType), [.inspection, .periodicReplacement])
    }

    /// 該当がなければ空です。
    ///
    /// 責務: 空入力と該当なしを確認します。
    func testReturnsEmptyWhenNothingMatches() {
        XCTAssertTrue(entries([]).isEmpty)
        XCTAssertTrue(entries([F.record(at: F.date(2025, 1, 1), items: [F.item(F.pads)])]).isEmpty)
    }

    /// 履歴の行は元の明細の ID を `itemID` に持ちます。
    ///
    /// 責務: `itemID` が明細と対応することを確認します。
    func testItemIDMatchesWorkItem() {
        let first = F.item(F.oil, .inspection)
        let second = F.item(F.oil, .periodicReplacement)
        let record = F.record(at: F.date(2025, 1, 1), items: [first, F.item(F.pads), second])

        XCTAssertEqual(entries([record]).map(\.itemID), [first.id, second.id])
    }

    /// `id` は `"<記録ID>-<明細ID>"` で、同じ記録内の同じ部品の明細でも重なりません。
    ///
    /// 責務: 識別子の形と一意性を確認します。
    func testIDCombinesRecordIDAndItemID() {
        let first = F.item(F.oil, .inspection)
        let second = F.item(F.oil, .periodicReplacement)
        let record = F.record(at: F.date(2025, 1, 1), items: [first, second])

        let result = entries([record])

        XCTAssertEqual(result.map(\.id), [
            "\(record.id.rawValue.uuidString)-\(first.id.uuidString)",
            "\(record.id.rawValue.uuidString)-\(second.id.uuidString)"
        ])
        XCTAssertEqual(Set(result.map(\.id)).count, 2)
    }
}
