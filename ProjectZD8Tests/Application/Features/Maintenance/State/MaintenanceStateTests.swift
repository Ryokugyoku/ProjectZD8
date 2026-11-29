import XCTest
@testable import ProjectZD8

/// `MaintenanceState` の絞り込み・履歴・最近の作業の計算プロパティを検証します。
///
/// 領域 ID と部品 ID は標準カタログと同じ値を使います(`engine.*`・`brakes.*`・`chassis.*`)。
@MainActor
final class MaintenanceStateTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func makeState(records: [MaintenanceRecord]) -> MaintenanceState {
        var state = MaintenanceState()
        state.selectedVehicleID = F.vehicleA
        state.records = records
        return state
    }

    /// 選択中の車両の記録だけを返します。
    ///
    /// 責務: 車両での絞り込みを確認します。
    func testVisibleRecordsFilterBySelectedVehicle() {
        let mine = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let other = F.record(vehicle: F.vehicleB, at: F.date(2025, 2, 1), items: [F.item(F.oil)])
        var state = makeState(records: [mine, other])

        XCTAssertEqual(state.visibleRecords.map(\.id), [mine.id])
        state.selectedVehicleID = F.vehicleB
        XCTAssertEqual(state.visibleRecords.map(\.id), [other.id])
    }

    /// 領域の絞り込みは、どれかの明細の部品がその領域なら表示します。
    ///
    /// 責務: 領域での絞り込み、複数領域にまたがる記録、部品なしの記録、解除を確認します。
    func testVisibleRecordsFilterByArea() {
        let engine = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let brakes = F.record(at: F.date(2025, 2, 1), items: [F.item(F.pads)])
        let both = F.record(at: F.date(2025, 3, 1), items: [F.item(F.tires), F.item(F.oil)])
        let partless = F.record(at: F.date(2025, 4, 1), items: [F.item(nil, .partReplacement, customPartName: "自作")])
        var state = makeState(records: [engine, brakes, both, partless])

        state.areaFilter = "engine"
        XCTAssertEqual(Set(state.visibleRecords.map(\.id)), [engine.id, both.id])
        state.areaFilter = "brakes"
        XCTAssertEqual(state.visibleRecords.map(\.id), [brakes.id])
        state.areaFilter = nil
        XCTAssertEqual(state.visibleRecords.count, 4)
    }

    /// 領域の絞り込みは車両の絞り込みと併用されます。
    ///
    /// 責務: 他の車両の同じ領域の記録が出ないことを確認します。
    func testAreaFilterCombinesWithVehicleFilter() {
        let mine = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let other = F.record(vehicle: F.vehicleB, at: F.date(2025, 2, 1), items: [F.item(F.oil)])
        var state = makeState(records: [mine, other])
        state.areaFilter = "engine"

        XCTAssertEqual(state.visibleRecords.map(\.id), [mine.id])
    }

    /// 部品別履歴は `historyPartID` の部品の明細を選択中の車両から返します。
    ///
    /// 責務: 履歴の対象部品・車両・未指定時の空を確認します。
    func testPartHistoryFollowsHistoryPartID() {
        let oilRecord = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let padsRecord = F.record(at: F.date(2025, 2, 1), items: [F.item(F.pads)])
        let otherVehicle = F.record(vehicle: F.vehicleB, at: F.date(2025, 3, 1), items: [F.item(F.oil)])
        var state = makeState(records: [oilRecord, padsRecord, otherVehicle])

        XCTAssertTrue(state.partHistory.isEmpty)
        state.historyPartID = F.oil
        XCTAssertEqual(state.partHistory.map(\.recordID), [oilRecord.id])
        state.historyPartID = F.pads
        XCTAssertEqual(state.partHistory.map(\.recordID), [padsRecord.id])
    }

    /// 最近の作業は4件までで、選択中の車両の記録から作ります。
    ///
    /// 責務: 件数の上限と車両の絞り込みを確認します。
    func testRecentShortcutsAreLimitedToFourForSelectedVehicle() {
        let parts = [F.oil, F.filter, F.plug, F.pads, F.tires]
        var records = parts.enumerated().map { index, part in
            F.record(at: F.date(2025, 1, index + 1), items: [F.item(part)])
        }
        records.append(F.record(vehicle: F.vehicleB, at: F.date(2025, 6, 1), items: [F.item(F.oil, .inspection)]))
        let state = makeState(records: records)

        let recent = state.recentShortcuts

        XCTAssertEqual(recent.count, 4)
        XCTAssertEqual(recent.flatMap(\.items).map(\.partID), [F.tires, F.pads, F.plug, F.filter])
    }

    /// 最近の作業は記録が3件なら3件です。
    ///
    /// 責務: 上限未満の件数がそのまま返ることを確認します。
    func testRecentShortcutsBelowLimit() {
        let state = makeState(records: [F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])])

        XCTAssertEqual(state.recentShortcuts.count, 1)
    }

    /// メンテナンス状況は、選択中の車両の記録と読み取り済みの走行距離で計算します。
    ///
    /// 責務: `odometerReadings` が現在の走行距離として使われることを確認します。
    func testDueStatusesUseOdometerReadingOfSelectedVehicle() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: nil)
        var state = makeState(records: [F.record(at: F.date(2025, 1, 1), odometer: 10_000, items: [F.item(F.oil, nextDue: interval)])])
        state.odometerReadings = [F.vehicleA: 19_000, F.vehicleB: 1]

        let result = state.dueStatuses(now: F.date(2025, 1, 15), calendar: F.calendar)

        XCTAssertEqual(result.map(\.partID), [F.oil])
        XCTAssertEqual(result.first?.remainingKilometers, 1_000)
        XCTAssertEqual(result.first?.level, .soon)
    }
}
