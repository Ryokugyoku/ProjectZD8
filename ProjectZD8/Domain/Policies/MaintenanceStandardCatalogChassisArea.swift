import Foundation

/// 標準カタログの「chassis」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogChassisArea {
    /// 領域です。
    static let area = B.area(
        "chassis",
        sections: [
            wheels,
            suspension,
            alignment,
            other
        ]
    )

    /// wheels 部位です。
    private static let wheels = B.section("chassis", "wheels", parts: [
        B.part("chassis.wheels.tires", .consumable, fields: [
            F.multiChoice("tire_position", ["front_left", "front_right", "rear_left", "rear_right", "spare"]),
            F.text("tire_size"),
            F.text("manufacture_week"),
            F.number("remaining_groove_mm", unit: "mm"),
            F.number("air_pressure_kpa", unit: "kPa")
        ], interval: MaintenanceInterval(months: 48)),
        B.part("chassis.wheels.wheels", .functional, fields: [F.text("wheel_size")])
    ])

    /// suspension 部位です。
    private static let suspension = B.section("chassis", "suspension", parts: [
        B.part("chassis.suspension.dampers_springs", .functional),
        B.part("chassis.suspension.arms", .functional),
        B.part("chassis.suspension.bushings", .consumable),
        B.part("chassis.suspension.hub_bearings", .functional)
    ])

    /// alignment 部位です。
    private static let alignment = B.section("chassis", "alignment", parts: [
        B.part("chassis.alignment.alignment", .service, fields: [
            F.number("toe_mm", unit: "mm"),
            F.number("camber_deg", unit: "°"),
            F.number("caster_deg", unit: "°")
        ])
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("chassis")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
