import Foundation

/// 標準カタログの「electrical」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogElectricalArea {
    /// 領域です。
    static let area = B.area(
        "electrical",
        sections: [
            power,
            lighting,
            control,
            wiring,
            accessories,
            other
        ]
    )

    /// power 部位です。
    private static let power = B.section("electrical", "power", parts: [
        B.part("electrical.power.battery", .consumable, fields: [
            F.text("battery_type"),
            F.number("cold_cranking_amps", unit: "A"),
            F.number("voltage_before_v", unit: "V")
        ], interval: MaintenanceInterval(months: 36))
    ])

    /// lighting 部位です。
    private static let lighting = B.section("electrical", "lighting", parts: [
        B.part("electrical.lighting.bulbs", .consumable, fields: [F.text("bulb_type")])
    ])

    /// control 部位です。
    private static let control = B.section("electrical", "control", parts: [
        B.part("electrical.control.sensors", .functional),
        B.part("electrical.control.ecu", .functional)
    ])

    /// wiring 部位です。
    private static let wiring = B.section("electrical", "wiring", parts: [
        B.part("electrical.wiring.fuses_wiring", .functional)
    ])

    /// accessories 部位です。
    private static let accessories = B.section("electrical", "accessories", parts: [
        B.part("electrical.accessories.aftermarket_electronics", .attachment)
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("electrical")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
