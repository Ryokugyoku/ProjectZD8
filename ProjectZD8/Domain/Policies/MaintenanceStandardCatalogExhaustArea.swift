import Foundation

/// 標準カタログの「exhaust」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogExhaustArea {
    /// 領域です。
    static let area = B.area(
        "exhaust",
        sections: [
            system,
            other
        ]
    )

    /// system 部位です。
    private static let system = B.section("exhaust", "system", parts: [
        B.part("exhaust.system.muffler", .functional),
        B.part("exhaust.system.catalytic_converter", .functional),
        B.part("exhaust.system.oxygen_sensors", .functional),
        B.part("exhaust.system.gaskets", .consumable)
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("exhaust")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
