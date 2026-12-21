import Foundation

/// 標準カタログの「drivetrain」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogDrivetrainArea {
    /// 領域です。
    static let area = B.area(
        "drivetrain",
        sections: [
            clutch,
            transmission,
            differential,
            shafts,
            other
        ]
    )

    /// clutch 部位です。
    private static let clutch = B.section("drivetrain", "clutch", parts: [
        B.part("drivetrain.clutch.disc", .consumable, fields: [F.remainingBeforeMM]),
        B.part("drivetrain.clutch.cover", .functional),
        B.part("drivetrain.clutch.release_bearing", .functional),
        B.part("drivetrain.clutch.fluid", .consumable, fields: [F.fluidGrade], interval: MaintenanceInterval(months: 24))
    ])

    /// transmission 部位です。
    private static let transmission = B.section("drivetrain", "transmission", parts: [
        B.part("drivetrain.transmission.fluid", .consumable, fields: [
            F.oilGrade,
            F.amountLiters
        ], interval: MaintenanceInterval(kilometers: 40_000, months: 48)),
        B.part("drivetrain.transmission.unit", .unit)
    ])

    /// differential 部位です。
    private static let differential = B.section("drivetrain", "differential", parts: [
        B.part("drivetrain.differential.oil", .consumable, fields: [
            F.oilGrade,
            F.amountLiters
        ], interval: MaintenanceInterval(kilometers: 40_000, months: 48)),
        B.part("drivetrain.differential.lsd", .functional),
        B.part("drivetrain.differential.unit", .unit)
    ])

    /// shafts 部位です。
    private static let shafts = B.section("drivetrain", "shafts", parts: [
        B.part("drivetrain.shafts.drive_shafts", .functional),
        B.part("drivetrain.shafts.cv_boots", .consumable),
        B.part("drivetrain.shafts.propeller_shaft", .functional)
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("drivetrain")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
