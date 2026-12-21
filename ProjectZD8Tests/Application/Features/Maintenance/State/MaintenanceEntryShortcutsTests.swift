import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `MaintenanceEntryShortcuts` の定番と最近の作業を検証します。
final class MaintenanceEntryShortcutsTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    /// 定番の id は仕様の順に並びます。
    ///
    /// 責務: §5.1 の表の id と順序が一致することを確認します。
    func testStandardIDsFollowSpecification() {
        XCTAssertEqual(MaintenanceEntryShortcuts.standard.map(\.id), [
            "oil_change", "oil_and_filter", "tires", "brake_pads", "battery",
            "wipers", "coolant", "spark_plugs", "air_filter", "brake_fluid"
        ])
    }

    /// 定番のローカライズキーは `maintenance.shortcut.<id>` です。
    ///
    /// 責務: キーの形を確認します。
    func testStandardLocalizationKeysUseIDSuffix() {
        for shortcut in MaintenanceEntryShortcuts.standard {
            XCTAssertEqual(shortcut.localizationKey, "maintenance.shortcut.\(shortcut.id)")
        }
    }

    /// 定番の明細は仕様の部品を順に並べ、すべて定期交換です。
    ///
    /// 責務: §5.1 の表の部品 ID を確認します。
    func testStandardItemsMatchSpecification() {
        let expected: [String: [String]] = [
            "oil_change": ["engine.lubrication.engine_oil"],
            "oil_and_filter": ["engine.lubrication.engine_oil", "engine.lubrication.oil_filter"],
            "tires": ["chassis.wheels.tires"],
            "brake_pads": ["brakes.friction.brake_pads"],
            "battery": ["electrical.power.battery"],
            "wipers": ["body.exterior.wipers"],
            "coolant": ["engine.cooling.coolant"],
            "spark_plugs": ["engine.ignition.spark_plugs"],
            "air_filter": ["engine.intake.air_filter"],
            "brake_fluid": ["brakes.hydraulics.fluid"]
        ]
        for shortcut in MaintenanceEntryShortcuts.standard {
            XCTAssertEqual(shortcut.items.map(\.partID.rawValue), expected[shortcut.id], shortcut.id)
            XCTAssertTrue(shortcut.items.allSatisfy { $0.workType == .periodicReplacement }, shortcut.id)
        }
    }

    /// 最近の作業は新しい順に並び、id とキーは部品と作業の型から決まります。
    ///
    /// 責務: 並び順と id・ローカライズキー・明細の形を確認します。
    func testRecentOrdersNewestFirstWithIDAndKey() {
        let records = [
            F.record(at: F.date(2025, 1, 1), items: [F.item(F.pads)]),
            F.record(at: F.date(2025, 3, 1), items: [F.item(F.oil)])
        ]

        let recent = MaintenanceEntryShortcuts.recent(records: records, vehicleID: F.vehicleA, catalog: F.catalog(), limit: 4)

        XCTAssertEqual(recent.map(\.id), [
            "recent.engine.lubrication.engine_oil.periodicReplacement",
            "recent.brakes.friction.brake_pads.periodicReplacement"
        ])
        XCTAssertEqual(recent[0].localizationKey, "part.engine.lubrication.engine_oil")
        XCTAssertEqual(recent[0].items, [MaintenanceEntryShortcut.Item(partID: F.oil, workType: .periodicReplacement)])
    }

    /// 他の車両と削除済みの記録は含めません。
    ///
    /// 責務: 車両の絞り込みと削除済みの除外を確認します。
    func testRecentExcludesOtherVehiclesAndDeletedRecords() {
        let records = [
            F.record(vehicle: F.vehicleB, at: F.date(2025, 4, 1), items: [F.item(F.tires)]),
            F.record(at: F.date(2025, 3, 1), deleted: true, items: [F.item(F.pads)]),
            F.record(at: F.date(2025, 2, 1), items: [F.item(F.oil)])
        ]

        let recent = MaintenanceEntryShortcuts.recent(records: records, vehicleID: F.vehicleA, catalog: F.catalog(), limit: 4)

        XCTAssertEqual(recent.flatMap(\.items).map(\.partID), [F.oil])
    }

    /// 同じ (部品, 作業の型) は重ねず、作業の型が違えば別に数えます。
    ///
    /// 責務: 重なりの除去を確認します。
    func testRecentDeduplicatesPartAndWorkTypePairs() {
        let records = [
            F.record(at: F.date(2025, 3, 1), items: [F.item(F.oil), F.item(F.oil, .inspection)]),
            F.record(at: F.date(2025, 2, 1), items: [F.item(F.oil)])
        ]

        let recent = MaintenanceEntryShortcuts.recent(records: records, vehicleID: F.vehicleA, catalog: F.catalog(), limit: 4)

        XCTAssertEqual(recent.map(\.id), [
            "recent.engine.lubrication.engine_oil.periodicReplacement",
            "recent.engine.lubrication.engine_oil.inspection"
        ])
    }

    /// 部品なしの明細は含めません。
    ///
    /// 責務: 自由記録の明細が最近の作業に出ないことを確認します。
    func testRecentSkipsItemsWithoutPart() {
        let records = [F.record(at: F.date(2025, 3, 1), items: [F.item(nil, .partReplacement, customPartName: "自作"), F.item(F.pads)])]

        let recent = MaintenanceEntryShortcuts.recent(records: records, vehicleID: F.vehicleA, catalog: F.catalog(), limit: 4)

        XCTAssertEqual(recent.flatMap(\.items).map(\.partID), [F.pads])
    }

    /// 件数は `limit` で打ち切り、0 なら空です。
    ///
    /// 責務: 上限の境界(ちょうど・超過・0)を確認します。
    func testRecentStopsAtLimit() {
        let records = [
            F.record(at: F.date(2025, 4, 1), items: [F.item(F.oil)]),
            F.record(at: F.date(2025, 3, 1), items: [F.item(F.pads)]),
            F.record(at: F.date(2025, 2, 1), items: [F.item(F.tires)])
        ]
        let catalog = F.catalog()

        XCTAssertEqual(MaintenanceEntryShortcuts.recent(records: records, vehicleID: F.vehicleA, catalog: catalog, limit: 2).count, 2)
        XCTAssertEqual(MaintenanceEntryShortcuts.recent(records: records, vehicleID: F.vehicleA, catalog: catalog, limit: 3).count, 3)
        XCTAssertEqual(MaintenanceEntryShortcuts.recent(records: records, vehicleID: F.vehicleA, catalog: catalog, limit: 10).count, 3)
        XCTAssertTrue(MaintenanceEntryShortcuts.recent(records: records, vehicleID: F.vehicleA, catalog: catalog, limit: 0).isEmpty)
    }

    /// 記録がなければ最近の作業は空です。
    ///
    /// 責務: 空入力の扱いを確認します。
    func testRecentIsEmptyWithoutRecords() {
        XCTAssertTrue(MaintenanceEntryShortcuts.recent(records: [], vehicleID: F.vehicleA, catalog: F.catalog(), limit: 4).isEmpty)
    }
}
