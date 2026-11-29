import XCTest
@testable import ProjectZD8

/// 標準整備カタログの部品ごとの作業の型(§4.2)と既定の次回目安(§4.4)を検証します。
final class MaintenanceStandardCatalogWorkTypeTests: XCTestCase {
    private let consumable: [MaintenanceWorkType] = [.periodicReplacement, .inspection, .partReplacement]
    private let functional: [MaintenanceWorkType] = [.inspection, .partReplacement, .overhaul, .installation, .troubleshooting]
    private let internalPart: [MaintenanceWorkType] = [.inspection, .partReplacement]
    private let unit: [MaintenanceWorkType] = [.inspection, .partReplacement, .unitSwap, .overhaul, .troubleshooting]

    /// 分類に代表の部品を当てはめ、作業の型が分類の配列と順序まで一致することを確認します。
    private func assertWorkTypes(_ ids: [String], _ expected: [MaintenanceWorkType], _ label: String) {
        for id in ids {
            let part = MaintenanceStandardCatalog.testPart(id)
            XCTAssertNotNil(part, "\(id) がない")
            XCTAssertEqual(part?.workTypes, expected, "\(label): \(id) の作業の型")
        }
    }

    /// 消耗品は 定期交換・点検・部品交換 です。
    ///
    /// 責務: 消耗品の代表部品の作業の型を確認します。
    func testConsumablePartsWorkTypes() {
        assertWorkTypes([
            "engine.lubrication.engine_oil", "engine.lubrication.oil_filter", "engine.ignition.spark_plugs",
            "engine.cooling.coolant", "engine.cooling.hoses", "chassis.wheels.tires", "brakes.friction.brake_pads",
            "brakes.friction.rotors", "electrical.power.battery", "electrical.lighting.bulbs", "body.exterior.wipers",
            "drivetrain.clutch.disc", "drivetrain.shafts.cv_boots", "chassis.suspension.bushings",
            "exhaust.system.gaskets", "air_conditioning.refrigerant.refrigerant", "air_conditioning.cabin.cabin_filter"
        ], consumable, "消耗品")
    }

    /// 機能部品は 点検・部品交換・オーバーホール・取付・不具合対応 です。
    ///
    /// 責務: 機能部品の代表部品の作業の型を確認します。
    func testFunctionalPartsWorkTypes() {
        assertWorkTypes([
            "engine.lubrication.oil_pump", "engine.intake.throttle", "engine.ignition.ignition_coils",
            "engine.fuel.injectors", "engine.cooling.radiator", "engine.timing_accessory.alternator",
            "brakes.hydraulics.calipers", "steering.gear.rack", "chassis.suspension.dampers_springs",
            "electrical.control.ecu", "exhaust.system.muffler", "body.exterior.glass", "drivetrain.differential.lsd"
        ], functional, "機能部品")
    }

    /// 内部部品は 点検・部品交換 です。
    ///
    /// 責務: エンジン内部部品の作業の型を確認します。
    func testInternalPartsWorkTypes() {
        assertWorkTypes([
            "engine.top_end.cylinder_head", "engine.top_end.camshafts", "engine.top_end.valves",
            "engine.top_end.head_gasket", "engine.bottom_end.crankshaft", "engine.bottom_end.connecting_rods",
            "engine.bottom_end.pistons_rings"
        ], internalPart, "内部部品")
    }

    /// ユニットは 点検・部品交換・載せ替え・オーバーホール・不具合対応 です。
    ///
    /// 責務: ユニット部品の作業の型を確認します。
    func testUnitPartsWorkTypes() {
        assertWorkTypes([
            "engine.assembly.engine", "drivetrain.transmission.unit", "drivetrain.differential.unit",
            "engine.forced_induction.turbocharger", "electrified.high_voltage.battery",
            "electrified.drive.motor", "electrified.drive.inverter"
        ], unit, "ユニット")
    }

    /// 作業・取付品の分類と、各領域の `other.other`(全7種)を確認します。
    ///
    /// 責務: 作業系の部品、後付け電装品、その他の作業の型を確認します。
    func testProcedureInstallationAndOtherWorkTypes() {
        assertWorkTypes(["chassis.alignment.alignment", "body.underbody.rust_proofing"],
                        [.inspection, .periodicReplacement], "作業")
        assertWorkTypes(["electrical.accessories.aftermarket_electronics"],
                        [.installation, .inspection, .partReplacement, .troubleshooting], "取付品")
        assertWorkTypes(MaintenanceStandardCatalogExpectation.areaIDs.map { "\($0).other.other" },
                        MaintenanceWorkType.allCases, "その他")
        XCTAssertEqual(MaintenanceWorkType.allCases.count, 7)
    }

    /// 既定の次回目安が §4.4 の表(16件)どおりです。
    ///
    /// 責務: 表の部品の距離と期間が一致することを確認します。
    func testDefaultIntervalsMatchSpecTable() {
        let table: [(String, Double?, Int?)] = [
            ("engine.lubrication.engine_oil", 5_000, 6), ("engine.lubrication.oil_filter", 10_000, 12),
            ("engine.intake.air_filter", 20_000, 24), ("engine.ignition.spark_plugs", 20_000, 24),
            ("engine.cooling.coolant", 40_000, 48), ("engine.timing_accessory.timing_belt_chain", 100_000, 120),
            ("engine.timing_accessory.accessory_belt", 50_000, 60), ("drivetrain.clutch.fluid", nil, 24),
            ("drivetrain.transmission.fluid", 40_000, 48), ("drivetrain.differential.oil", 40_000, 48),
            ("chassis.wheels.tires", nil, 48), ("brakes.hydraulics.fluid", nil, 24),
            ("steering.power_steering.fluid", nil, 48), ("electrical.power.battery", nil, 36),
            ("air_conditioning.cabin.cabin_filter", 15_000, 12), ("body.exterior.wipers", nil, 12)
        ]
        XCTAssertEqual(table.count, 16)
        for (id, km, months) in table {
            let interval = MaintenanceStandardCatalog.testPart(id)?.defaultInterval
            XCTAssertEqual(interval, MaintenanceInterval(kilometers: km, months: months), "\(id) の既定の次回目安")
        }
    }

    /// 表にない部品の既定の次回目安は nil で、nil でない部品はちょうど16件です。
    ///
    /// 責務: 表外の部品に目安が付いていないことを確認します。
    func testPartsOutsideTableHaveNoDefaultInterval() {
        for id in ["engine.lubrication.oil_pump", "brakes.friction.brake_pads", "engine.fuel.fuel_filter",
                   "engine.other.other", "electrified.high_voltage.battery", "engine.assembly.engine"] {
            XCTAssertNil(MaintenanceStandardCatalog.testPart(id)?.defaultInterval, "\(id) に目安がある")
        }
        let withInterval = MaintenanceStandardCatalog.catalog.allParts.filter { $0.defaultInterval != nil }
        XCTAssertEqual(withInterval.count, 16, "目安を持つ部品: \(withInterval.map(\.id.rawValue))")
    }
}
