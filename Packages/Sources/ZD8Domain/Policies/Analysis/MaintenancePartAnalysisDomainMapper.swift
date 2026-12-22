import Foundation

/// 解析第 2 層の部位別画面と整備記録を対応付ける 4 つの解析ドメインです。
nonisolated public enum AnalysisMaintenanceDomain: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// エンジン本体・潤滑・吸気・燃料・点火・排気に関するドメインです（#13）。
    case engine
    /// 冷却系・インタークーラー・油温熱負荷管理に関するドメインです（#14）。
    case thermalManagement
    /// クラッチ・トランスミッション・デフ・駆動軸に関するドメインです（#15）。
    case drivetrain
    /// バッテリー・オルタネーター・電装制御・高電圧系に関するドメインです（#17）。
    case electrical

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.maintenance_domain.\(rawValue)"
    }
}

/// 既存 `MaintenanceStandardCatalog`（89 部品）を解析 4 ドメインへ厳密に分類するポリシーです。
nonisolated public enum MaintenancePartAnalysisDomainMapper {
    /// エンジン（#13）に属する標準部品 ID 一覧です（27 件）。
    private static let enginePartIDs: Set<String> = [
        "engine.assembly.engine",
        "engine.bottom_end.crankshaft",
        "engine.bottom_end.connecting_rods",
        "engine.bottom_end.pistons_rings",
        "engine.bottom_end.bearings",
        "engine.top_end.cylinder_head",
        "engine.top_end.camshafts",
        "engine.top_end.valves",
        "engine.top_end.head_gasket",
        "engine.ignition.spark_plugs",
        "engine.ignition.ignition_coils",
        "engine.intake.air_filter",
        "engine.intake.throttle",
        "engine.fuel.fuel_filter",
        "engine.fuel.injectors",
        "engine.fuel.fuel_pump",
        "engine.lubrication.engine_oil",
        "engine.lubrication.oil_filter",
        "engine.lubrication.oil_pump",
        "engine.timing_accessory.timing_belt_chain",
        "engine.timing_accessory.accessory_belt",
        "engine.timing_accessory.tensioner",
        "engine.forced_induction.turbocharger",
        "exhaust.system.muffler",
        "exhaust.system.catalytic_converter",
        "exhaust.system.oxygen_sensors",
        "exhaust.system.gaskets",
    ]

    /// 熱マネジメント（#14）に属する標準部品 ID 一覧です（7 件、`engine_oil` を共有）。
    private static let thermalManagementPartIDs: Set<String> = [
        "engine.lubrication.engine_oil",
        "engine.cooling.coolant",
        "engine.cooling.radiator",
        "engine.cooling.water_pump",
        "engine.cooling.thermostat",
        "engine.cooling.hoses",
        "engine.forced_induction.intercooler",
    ]

    /// 駆動・ミッション（#15）に属する標準部品 ID 一覧です（12 件、`drivetrain.other.other` 除外）。
    private static let drivetrainPartIDs: Set<String> = [
        "drivetrain.clutch.disc",
        "drivetrain.clutch.cover",
        "drivetrain.clutch.release_bearing",
        "drivetrain.clutch.fluid",
        "drivetrain.transmission.fluid",
        "drivetrain.transmission.unit",
        "drivetrain.differential.oil",
        "drivetrain.differential.lsd",
        "drivetrain.differential.unit",
        "drivetrain.shafts.drive_shafts",
        "drivetrain.shafts.cv_boots",
        "drivetrain.shafts.propeller_shaft",
    ]

    /// 電装（#17）に属する標準部品 ID 一覧です（10 件）。
    private static let electricalPartIDs: Set<String> = [
        "electrical.power.battery",
        "electrical.lighting.bulbs",
        "electrical.control.sensors",
        "electrical.control.ecu",
        "electrical.wiring.fuses_wiring",
        "electrical.accessories.aftermarket_electronics",
        "engine.timing_accessory.alternator",
        "electrified.high_voltage.battery",
        "electrified.drive.motor",
        "electrified.drive.inverter",
    ]

    /// 指定した部品 ID が所属する解析ドメイン集合を返します。
    ///
    /// 責務: 既存 89 部品を 4 ドメインへ厳密に割り当て、対象外（足回り・ブレーキ・エアコン・車体・`*.other.other`）には空集合を返します。
    /// なお `engine.lubrication.engine_oil` は `.engine` と `.thermalManagement` の両方を返します。
    /// - Parameter partID: 標準カタログの部品 ID 文字列。
    /// - Returns: 所属する解析ドメインの集合。
    public static func domains(for partID: String) -> Set<AnalysisMaintenanceDomain> {
        var result: Set<AnalysisMaintenanceDomain> = []
        if enginePartIDs.contains(partID) {
            result.insert(.engine)
        }
        if thermalManagementPartIDs.contains(partID) {
            result.insert(.thermalManagement)
        }
        if drivetrainPartIDs.contains(partID) {
            result.insert(.drivetrain)
        }
        if electricalPartIDs.contains(partID) {
            result.insert(.electrical)
        }
        return result
    }

    /// 指定した型付き部品 ID が所属する解析ドメイン集合を返します。
    ///
    /// 責務: `MaintenanceCatalogPartID` から所属解析ドメイン集合を取得します。
    /// - Parameter partID: 型付き標準カタログ部品 ID。
    /// - Returns: 所属する解析ドメインの集合。
    public static func domains(for partID: MaintenanceCatalogPartID) -> Set<AnalysisMaintenanceDomain> {
        domains(for: partID.rawValue)
    }

    /// 指定した解析ドメインに属する標準部品 ID 集合を返します。
    ///
    /// 責務: 部位別画面でフィルタリング対象とする標準部品 ID 一覧を提供します。
    /// - Parameter domain: 対象の解析ドメイン。
    /// - Returns: 該当ドメインに属する標準部品 ID 集合。
    public static func partIDs(in domain: AnalysisMaintenanceDomain) -> Set<String> {
        switch domain {
        case .engine:
            return enginePartIDs
        case .thermalManagement:
            return thermalManagementPartIDs
        case .drivetrain:
            return drivetrainPartIDs
        case .electrical:
            return electricalPartIDs
        }
    }

    /// 指定した部品 ID が指定ドメインに属するかを判定します。
    ///
    /// 責務: 単一ドメイン画面での整備レコード抽出可否を返します。
    /// - Parameters:
    ///   - partID: 標準カタログの部品 ID 文字列。
    ///   - domain: 判定対象の解析ドメイン。
    /// - Returns: 対象ドメインに属する場合 `true`。
    public static func belongs(_ partID: String, to domain: AnalysisMaintenanceDomain) -> Bool {
        partIDs(in: domain).contains(partID)
    }
}
