import Foundation

/// 標準カタログの「brakes」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogBrakesArea {
    /// 領域です。
    static let area = B.area(
        "brakes",
        sections: [
            friction,
            hydraulics,
            other
        ]
    )

    /// friction 部位です。
    private static let friction = B.section("brakes", "friction", parts: [
        B.part("brakes.friction.brake_pads", .consumable, fields: [F.frontRear, F.remainingBeforeMM, F.flag("rotors_replaced")]),
        B.part("brakes.friction.rotors", .consumable, fields: [F.frontRear, F.number("thickness_mm", unit: "mm")]),
        B.part("brakes.friction.shoes", .consumable, fields: [F.frontRear, F.remainingBeforeMM])
    ])

    /// hydraulics 部位です。
    private static let hydraulics = B.section("brakes", "hydraulics", parts: [
        B.part("brakes.hydraulics.fluid", .consumable, fields: [F.fluidGrade, F.amountLiters], interval: MaintenanceInterval(months: 24)),
        B.part("brakes.hydraulics.calipers", .functional),
        B.part("brakes.hydraulics.hoses", .consumable)
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("brakes")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
