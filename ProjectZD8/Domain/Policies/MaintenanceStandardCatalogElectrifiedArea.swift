import Foundation

/// 標準カタログの「electrified」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogElectrifiedArea {
    /// 領域です。
    static let area = B.area(
        "electrified",
        sections: [
            highVoltage,
            drive,
            other
        ]
    )

    /// high_voltage 部位です。
    private static let highVoltage = B.section("electrified", "high_voltage", parts: [
        B.part("electrified.high_voltage.battery", .unit, fields: [F.number("state_of_health", unit: "%")])
    ])

    /// drive 部位です。
    private static let drive = B.section("electrified", "drive", parts: [
        B.part("electrified.drive.motor", .unit),
        B.part("electrified.drive.inverter", .unit)
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("electrified")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
