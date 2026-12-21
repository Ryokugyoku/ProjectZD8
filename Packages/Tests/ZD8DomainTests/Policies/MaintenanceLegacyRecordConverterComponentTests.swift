import Foundation
import XCTest
@testable import ZD8Domain
import ZD8DomainTestSupport

/// 旧形式の部品(全29種)から新しい部品IDへの対応を検証します。
final class MaintenanceLegacyRecordConverterComponentTests: XCTestCase {
    /// 計画 §3.3 の部品対応表です(旧 raw value → 部品ID。`other` は `nil`)。
    private static let table: [(legacy: String, partID: String?)] = [
        ("engineOil", "engine.lubrication.engine_oil"),
        ("oilFilter", "engine.lubrication.oil_filter"),
        ("airFilter", "engine.intake.air_filter"),
        ("tires", "chassis.wheels.tires"),
        ("brakePads", "brakes.friction.brake_pads"),
        ("auxiliaryBattery", "electrical.power.battery"),
        ("wipers", "body.exterior.wipers"),
        ("coolant", "engine.cooling.coolant"),
        ("transmissionFluid", "drivetrain.transmission.fluid"),
        ("differentialFluid", "drivetrain.differential.oil"),
        ("sparkPlugs", "engine.ignition.spark_plugs"),
        ("belts", "engine.timing_accessory.accessory_belt"),
        ("bulbs", "electrical.lighting.bulbs"),
        ("engineAssembly", "engine.assembly.engine"),
        ("transmission", "drivetrain.transmission.unit"),
        ("driveline", "drivetrain.other.other"),
        ("suspension", "chassis.other.other"),
        ("steering", "steering.other.other"),
        ("brakingSystem", "brakes.other.other"),
        ("exhaust", "exhaust.other.other"),
        ("fuelSystem", "engine.other.other"),
        ("coolingSystem", "engine.other.other"),
        ("electrical", "electrical.other.other"),
        ("airConditioning", "air_conditioning.other.other"),
        ("safetySystem", "electrical.other.other"),
        ("highVoltageBattery", "electrified.high_voltage.battery"),
        ("tractionMotor", "electrified.drive.motor"),
        ("bodyFrame", "body.other.other"),
        ("other", nil)
    ]

    /// 対応表が旧29種を重複なく含むことを確認します。
    ///
    /// 責務: 表自体の取りこぼし(件数・重複)を防ぎ、網羅の前提を固定します。
    func testTableCoversAllTwentyNineLegacyComponentsOnce() {
        XCTAssertEqual(Self.table.count, 29)
        XCTAssertEqual(Set(Self.table.map(\.legacy)).count, 29)
    }

    /// 旧の全部品が表どおりの部品IDへ変換されることを確認します。
    ///
    /// 責務: 29種すべてについて `partID` が仕様の値(`other` は `nil`)になることを確認します。
    func testEveryLegacyComponentMapsToSpecifiedPartID() throws {
        for entry in Self.table {
            let item = try MaintenanceLegacyJSONFixtures.convertedItem(
                kind: "light",
                component: entry.legacy,
                operation: "inspection"
            )
            let expected = entry.partID.map { MaintenanceCatalogPartID(rawValue: $0) }
            XCTAssertEqual(item.partID, expected, "component: \(entry.legacy)")
        }
    }

    /// 旧の部品の raw value が `legacyComponent` に選択値として残ることを確認します。
    ///
    /// 責務: 部品の対応が粗くても元の部品を失わないことを29種で確認します。
    func testLegacyComponentRawValueIsKeptAsChoice() throws {
        for entry in Self.table {
            let item = try MaintenanceLegacyJSONFixtures.convertedItem(
                kind: "heavy",
                component: entry.legacy,
                operation: "repair"
            )
            XCTAssertEqual(item.fieldValues[.legacyComponent], .choice(entry.legacy), "component: \(entry.legacy)")
        }
    }
}
