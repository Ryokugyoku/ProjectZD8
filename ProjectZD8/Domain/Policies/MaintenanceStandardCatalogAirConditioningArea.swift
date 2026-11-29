import Foundation

/// 標準カタログの「air_conditioning」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogAirConditioningArea {
    /// 領域です。
    static let area = B.area(
        "air_conditioning",
        sections: [
            refrigerant,
            cabin,
            other
        ]
    )

    /// refrigerant 部位です。
    private static let refrigerant = B.section("air_conditioning", "refrigerant", parts: [
        B.part("air_conditioning.refrigerant.refrigerant", .consumable, fields: [F.text("refrigerant_type"), F.number("amount_grams", unit: "g")]),
        B.part("air_conditioning.refrigerant.compressor", .functional)
    ])

    /// cabin 部位です。
    private static let cabin = B.section("air_conditioning", "cabin", parts: [
        B.part("air_conditioning.cabin.cabin_filter", .consumable, interval: MaintenanceInterval(kilometers: 15_000, months: 12))
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("air_conditioning")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
