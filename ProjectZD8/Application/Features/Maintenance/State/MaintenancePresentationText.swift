/// 整備区分を固定ローカライズキーへ写像します。
extension MaintenanceKind {
    /// 画面表示に使用する固定String Catalogキーです。
    var localizationKey: String {
        switch self {
        case .light: "maintenance.kind.light"
        case .heavy: "maintenance.kind.heavy"
        }
    }
}

/// 作業の型を固定ローカライズキーへ写像します。
extension MaintenanceWorkType {
    /// 画面表示に使用する固定String Catalogキーです。
    var localizationKey: String {
        switch self {
        case .periodicReplacement: "maintenance.work_type.periodic_replacement"
        case .inspection: "maintenance.work_type.inspection"
        case .partReplacement: "maintenance.work_type.part_replacement"
        case .unitSwap: "maintenance.work_type.unit_swap"
        case .overhaul: "maintenance.work_type.overhaul"
        case .installation: "maintenance.work_type.installation"
        case .troubleshooting: "maintenance.work_type.troubleshooting"
        }
    }
}
