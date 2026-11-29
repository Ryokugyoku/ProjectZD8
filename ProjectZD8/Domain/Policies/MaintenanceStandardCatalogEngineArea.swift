import Foundation

/// 標準カタログの「engine」領域のデータ表です。
nonisolated enum MaintenanceStandardCatalogEngineArea {
    /// 領域です。
    static let area = B.area(
        "engine",
        sections: [
            lubrication,
            intake,
            ignition,
            fuel,
            cooling,
            topEnd,
            bottomEnd,
            timingAccessory,
            forcedInduction,
            assembly,
            other
        ]
    )

    /// lubrication 部位です。
    private static let lubrication = B.section("engine", "lubrication", parts: [
        B.part("engine.lubrication.engine_oil", .consumable, fields: [
            F.choice("viscosity", ["0w16", "0w20", "0w30", "5w20", "5w30", "5w40", "10w30", "10w40", "15w40", "15w50"]),
            F.text("oil_standard"),
            F.amountLiters,
            F.flag("filter_replaced")
        ], interval: MaintenanceInterval(kilometers: 5_000, months: 6)),
        B.part("engine.lubrication.oil_filter", .consumable, interval: MaintenanceInterval(kilometers: 10_000, months: 12)),
        B.part("engine.lubrication.oil_pump", .functional)
    ])

    /// intake 部位です。
    private static let intake = B.section("engine", "intake", parts: [
        B.part("engine.intake.air_filter", .consumable, interval: MaintenanceInterval(kilometers: 20_000, months: 24)),
        B.part("engine.intake.throttle", .functional)
    ])

    /// ignition 部位です。
    private static let ignition = B.section("engine", "ignition", parts: [
        B.part("engine.ignition.spark_plugs", .consumable, fields: [
            F.text("heat_range"),
            F.number("plug_gap_mm", unit: "mm")
        ], interval: MaintenanceInterval(kilometers: 20_000, months: 24)),
        B.part("engine.ignition.ignition_coils", .functional)
    ])

    /// fuel 部位です。
    private static let fuel = B.section("engine", "fuel", parts: [
        B.part("engine.fuel.fuel_filter", .consumable),
        B.part("engine.fuel.injectors", .functional),
        B.part("engine.fuel.fuel_pump", .functional)
    ])

    /// cooling 部位です。
    private static let cooling = B.section("engine", "cooling", parts: [
        B.part("engine.cooling.coolant", .consumable, fields: [
            F.amountLiters,
            F.number("coolant_concentration", unit: "%")
        ], interval: MaintenanceInterval(kilometers: 40_000, months: 48)),
        B.part("engine.cooling.radiator", .functional),
        B.part("engine.cooling.water_pump", .functional),
        B.part("engine.cooling.thermostat", .functional),
        B.part("engine.cooling.hoses", .consumable)
    ])

    /// top_end 部位です。
    private static let topEnd = B.section("engine", "top_end", parts: [
        B.part("engine.top_end.cylinder_head", .internalPart, fields: [F.number("head_flatness_mm", unit: "mm")]),
        B.part("engine.top_end.camshafts", .internalPart),
        B.part("engine.top_end.valves", .internalPart, fields: [F.number("valve_clearance_mm", unit: "mm")]),
        B.part("engine.top_end.head_gasket", .internalPart)
    ])

    /// bottom_end 部位です。
    private static let bottomEnd = B.section("engine", "bottom_end", parts: [
        B.part("engine.bottom_end.crankshaft", .internalPart, fields: [
            F.number("journal_diameter_mm", unit: "mm"),
            F.runoutMM,
            F.flag("ground"),
            F.number("undersize_mm", unit: "mm"),
            F.text("bearing_selection")
        ]),
        B.part("engine.bottom_end.connecting_rods", .internalPart),
        B.part("engine.bottom_end.pistons_rings", .internalPart, fields: [F.number("piston_clearance_mm", unit: "mm")]),
        B.part("engine.bottom_end.bearings", .internalPart, fields: [F.number("oil_clearance_mm", unit: "mm")])
    ])

    /// timing_accessory 部位です。
    private static let timingAccessory = B.section("engine", "timing_accessory", parts: [
        B.part("engine.timing_accessory.timing_belt_chain", .consumable, interval: MaintenanceInterval(kilometers: 100_000, months: 120)),
        B.part("engine.timing_accessory.accessory_belt", .consumable, interval: MaintenanceInterval(kilometers: 50_000, months: 60)),
        B.part("engine.timing_accessory.alternator", .functional),
        B.part("engine.timing_accessory.tensioner", .functional)
    ])

    /// forced_induction 部位です。
    private static let forcedInduction = B.section("engine", "forced_induction", parts: [
        B.part("engine.forced_induction.turbocharger", .unit),
        B.part("engine.forced_induction.intercooler", .functional)
    ])

    /// assembly 部位です。
    private static let assembly = B.section("engine", "assembly", parts: [
        B.part("engine.assembly.engine", .unit)
    ])

    /// 「その他」部位です。
    private static let other = B.otherSection("engine")

    /// 組み立て補助の別名です。
    private typealias B = MaintenanceStandardCatalogBuilder
    /// 項目定義の別名です。
    private typealias F = MaintenanceStandardFields
}
