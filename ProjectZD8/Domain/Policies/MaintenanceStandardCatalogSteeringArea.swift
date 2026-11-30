import Foundation

/// 標準カタログの「steering」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogSteeringArea {
    /// 領域です。
    static let area = B.area(
        "steering",
        sections: [
            gear,
            powerSteering,
            other
        ]
    )

    /// gear 部位です。
    private static let gear = B.section("steering", "gear", parts: [
        B.part("steering.gear.rack", .functional),
        B.part("steering.gear.tie_rods", .functional)
    ])

    /// power_steering 部位です。
    private static let powerSteering = B.section("steering", "power_steering", parts: [
        B.part("steering.power_steering.fluid", .consumable, fields: [F.fluidGrade, F.amountLiters], interval: MaintenanceInterval(months: 48))
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("steering")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
