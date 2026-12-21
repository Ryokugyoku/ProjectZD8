import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 損傷の記録が、メンテナンス状況・部品別履歴・最近の作業・「前回と同じ」・一覧の絞り込みでどう扱われるかを検証します。
///
/// 損傷の記録には、除外されなければ結果に現れる明細(オイル)を持たせ、除外そのものを確かめます。
final class MaintenanceDamageExclusionTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private let viscosity = MaintenanceFieldID(rawValue: "viscosity")

    private func damageWithOil(at date: Date, fieldValues: [MaintenanceFieldID: MaintenanceFieldValue] = [:]) -> MaintenanceRecord {
        F.damageRecord(
            at: date, odometer: 99_000,
            items: [F.item(F.oil, nextDue: MaintenanceInterval(kilometers: 1_000, months: 1), fieldValues: fieldValues)]
        )
    }

    /// 損傷の記録はメンテナンス状況に出ません。
    ///
    /// 責務: 損傷の記録だけなら空、通常の記録があればその記録の目安が使われることを確認します。
    func testDueStatusIgnoresDamageRecords() {
        let normalInterval = MaintenanceInterval(kilometers: 10_000, months: 12)
        let normal = F.record(at: F.date(2025, 1, 1), odometer: 10_000, items: [F.item(F.oil, nextDue: normalInterval)])
        func statuses(_ records: [MaintenanceRecord]) -> [MaintenanceDueStatus] {
            MaintenanceDueStatusCalculator.statuses(
                records: records, vehicleID: F.vehicleA, catalog: F.catalog(),
                currentOdometer: 10_500, now: F.date(2025, 2, 1), calendar: F.calendar
            )
        }

        XCTAssertTrue(statuses([damageWithOil(at: F.date(2025, 1, 20))]).isEmpty)
        let mixed = statuses([normal, damageWithOil(at: F.date(2025, 1, 20))])
        XCTAssertEqual(mixed.map(\.partID), [F.oil])
        XCTAssertEqual(mixed, statuses([normal]))
    }

    /// 損傷の記録は部品別履歴に出ません。
    ///
    /// 責務: 明細を持つ損傷の記録が履歴の件数に入らないことを確認します。
    func testPartHistoryIgnoresDamageRecords() {
        let normal = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let damage = damageWithOil(at: F.date(2025, 3, 1))

        let entries = MaintenancePartHistory.entries(records: [normal, damage], vehicleID: F.vehicleA, partID: F.oil)

        XCTAssertEqual(entries.map(\.recordID), [normal.id])
    }

    /// 損傷の記録は最近の作業に出ません。
    ///
    /// 責務: 損傷の記録が一番新しくても、通常の記録だけから入口を作ることを確認します。
    func testRecentShortcutsIgnoreDamageRecords() {
        let normal = F.record(at: F.date(2025, 1, 1), items: [F.item(F.pads)])
        let damage = damageWithOil(at: F.date(2025, 3, 1))

        let recent = MaintenanceEntryShortcuts.recent(
            records: [damage, normal], vehicleID: F.vehicleA, catalog: F.catalog(), limit: 4
        )

        XCTAssertEqual(recent.flatMap(\.items).map(\.partID), [F.pads])
        XCTAssertTrue(
            MaintenanceEntryShortcuts.recent(records: [damage], vehicleID: F.vehicleA, catalog: F.catalog(), limit: 4).isEmpty
        )
    }

    /// 「前回と同じ」は、損傷の記録が一番新しくてもその前の通常の記録から写します。
    ///
    /// 責務: 項目値の写し元から損傷の記録が除かれることを確認します。
    func testWorkItemCopiesFromNormalRecordEvenIfDamageIsNewest() {
        let normal = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil, fieldValues: [viscosity: .text("5W-30")])])
        let damage = damageWithOil(at: F.date(2025, 3, 1), fieldValues: [viscosity: .text("DAMAGE")])

        let item = MaintenanceDraftFactory.makeWorkItem(
            partID: F.oil, workType: .periodicReplacement, vehicleID: F.vehicleA,
            records: [normal, damage], catalog: F.catalog()
        )

        XCTAssertEqual(item.fieldValues, [viscosity: .text("5W-30")])
        // 損傷の記録の明細の目安(1,000km・1か月)ではなく、カタログの既定になります。
        XCTAssertEqual(item.nextDue, MaintenanceInterval(kilometers: 10_000, months: 12))
        XCTAssertNotEqual(item.nextDue, MaintenanceInterval(kilometers: 1_000, months: 1))
    }

    private func makeState(_ records: [MaintenanceRecord]) -> MaintenanceState {
        var state = MaintenanceState()
        state.selectedVehicleID = F.vehicleA
        state.records = records
        return state
    }

    /// 領域の絞り込みが nil か `body` の時だけ、損傷の記録を表示します。
    ///
    /// 責務: 領域なし・body では表示し、他の領域では出さないことを確認します。
    @MainActor
    func testVisibleRecordsShowDamageOnlyForNilOrBodyArea() {
        let damage = F.damageRecord(at: F.date(2025, 3, 1))
        let engine = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        var state = makeState([damage, engine])

        state.areaFilter = nil
        XCTAssertEqual(Set(state.visibleRecords.map(\.id)), [damage.id, engine.id])
        state.areaFilter = "body"
        XCTAssertEqual(state.visibleRecords.map(\.id), [damage.id])
        state.areaFilter = "engine"
        XCTAssertEqual(state.visibleRecords.map(\.id), [engine.id])
        state.areaFilter = "brakes"
        XCTAssertTrue(state.visibleRecords.isEmpty)
    }

    /// 他の車両の損傷の記録は、選択車両の一覧に出ません。
    ///
    /// 責務: 車両の絞り込みが損傷の記録にも効くことを確認します。
    @MainActor
    func testVisibleRecordsFilterDamageByVehicle() {
        let mine = F.damageRecord(at: F.date(2025, 3, 1))
        let other = F.damageRecord(vehicle: F.vehicleB, at: F.date(2025, 3, 2))

        XCTAssertEqual(makeState([mine, other]).visibleRecords.map(\.id), [mine.id])
    }
}
