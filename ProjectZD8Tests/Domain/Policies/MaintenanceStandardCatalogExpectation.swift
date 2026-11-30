import Foundation
@testable import ProjectZD8

/// 標準整備カタログのテストが共有する、仕様書(§1.3・§4)から手で書いた期待値です。
enum MaintenanceStandardCatalogExpectation {
    /// §1.3 の表の領域順です。各領域の部位は `部位:部品,部品` の形で並べ、`other:other` を含みます。
    static let tree: [(area: String, sections: [String])] = [
        ("engine", [
            "lubrication:engine_oil,oil_filter,oil_pump", "intake:air_filter,throttle",
            "ignition:spark_plugs,ignition_coils", "fuel:fuel_filter,injectors,fuel_pump",
            "cooling:coolant,radiator,water_pump,thermostat,hoses",
            "top_end:cylinder_head,camshafts,valves,head_gasket",
            "bottom_end:crankshaft,connecting_rods,pistons_rings,bearings",
            "timing_accessory:timing_belt_chain,accessory_belt,alternator,tensioner",
            "forced_induction:turbocharger,intercooler", "assembly:engine", "other:other"
        ]),
        ("drivetrain", [
            "clutch:disc,cover,release_bearing,fluid", "transmission:fluid,unit",
            "differential:oil,lsd,unit", "shafts:drive_shafts,cv_boots,propeller_shaft", "other:other"
        ]),
        ("chassis", [
            "wheels:tires,wheels", "suspension:dampers_springs,arms,bushings,hub_bearings",
            "alignment:alignment", "other:other"
        ]),
        ("brakes", ["friction:brake_pads,rotors,shoes", "hydraulics:fluid,calipers,hoses", "other:other"]),
        ("steering", ["gear:rack,tie_rods", "power_steering:fluid", "other:other"]),
        ("electrical", [
            "power:battery", "lighting:bulbs", "control:sensors,ecu", "wiring:fuses_wiring",
            "accessories:aftermarket_electronics", "other:other"
        ]),
        ("air_conditioning", ["refrigerant:refrigerant,compressor", "cabin:cabin_filter", "other:other"]),
        ("exhaust", ["system:muffler,catalytic_converter,oxygen_sensors,gaskets", "other:other"]),
        ("body", ["exterior:wipers,glass,panels_paint", "interior:interior", "underbody:rust_proofing", "other:other"]),
        ("electrified", ["high_voltage:battery", "drive:motor,inverter", "other:other"])
    ]

    /// 領域 ID の期待する並びです。
    static var areaIDs: [String] { tree.map(\.area) }

    /// 領域ごとの期待する部位 ID の集合です。
    static var sectionIDsByArea: [String: Set<String>] {
        Dictionary(uniqueKeysWithValues: tree.map { area, sections in
            (area, Set(sections.map { String($0.split(separator: ":")[0]) }))
        })
    }

    /// 期待する全部品 ID(`領域.部位.部品`)の配列です。
    static var partIDs: [String] {
        tree.flatMap { area, sections in
            sections.flatMap { partIDs(area: area, spec: $0) }
        }
    }

    /// 領域と `部位:部品,部品` 形式の指定から、部品 ID の配列を作ります。
    ///
    /// 責務: 1つの部位指定を `領域.部位.部品` の ID へ展開します。
    private static func partIDs(area: String, spec: String) -> [String] {
        let pair = spec.split(separator: ":")
        return pair[1].split(separator: ",").map { "\(area).\(pair[0]).\($0)" }
    }
}

extension MaintenanceFieldKind {
    /// 種類を比較しやすい文字列にします。選択肢の ID は昇順に並べます。
    ///
    /// 責務: 入力形式を `text` / `number:km` / `choice:a,b` / `multiChoice:a,b` / `flag` の形で表します。
    var testDescription: String {
        switch self {
        case .text: return "text"
        case .number(let unit): return "number:\(unit ?? "")"
        case .choice(let options): return "choice:" + options.map(\.id).sorted().joined(separator: ",")
        case .multiChoice(let options): return "multiChoice:" + options.map(\.id).sorted().joined(separator: ",")
        case .flag: return "flag"
        }
    }

    /// 選択式の選択肢です。選択式でなければ nil です。
    var testOptions: [MaintenanceFieldOption]? {
        switch self {
        case .choice(let options), .multiChoice(let options): return options
        default: return nil
        }
    }
}

extension MaintenanceStandardCatalog {
    /// テスト用に、IDの文字列から部品を引きます。
    ///
    /// 責務: 部品がなければ nil を返します。
    static func testPart(_ id: String) -> MaintenanceCatalogPart? {
        catalog.part(for: MaintenanceCatalogPartID(rawValue: id))
    }
}
