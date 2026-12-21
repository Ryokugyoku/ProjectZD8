import Foundation

/// 標準カタログの「body」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogBodyArea {
    /// 領域です。
    static let area = B.area(
        "body",
        sections: [
            exterior,
            interior,
            underbody,
            other
        ]
    )

    /// exterior 部位です。
    private static let exterior = B.section("body", "exterior", parts: [
        B.part("body.exterior.wipers", .consumable, fields: [
            F.frontRear,
            F.number("blade_length_mm", unit: "mm")
        ], interval: MaintenanceInterval(months: 12)),
        B.part("body.exterior.glass", .functional),
        B.part("body.exterior.panels_paint", .functional)
    ])

    /// interior 部位です。
    private static let interior = B.section("body", "interior", parts: [
        B.part("body.interior.interior", .functional)
    ])

    /// underbody 部位です。
    private static let underbody = B.section("body", "underbody", parts: [
        B.part("body.underbody.rust_proofing", .service)
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("body")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
