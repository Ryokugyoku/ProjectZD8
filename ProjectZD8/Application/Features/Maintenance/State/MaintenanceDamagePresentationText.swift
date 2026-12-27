import ZD8Domain
/// 傷の場所を固定ローカライズキーへ写像します。
nonisolated extension MaintenanceDamageLocation {
    /// 画面表示に使用する固定String Catalogキーです。
    var localizationKey: String { "maintenance.damage.location.\(rawValue)" }
}

/// 傷の種類を固定ローカライズキーへ写像します。
nonisolated extension MaintenanceDamageKind {
    /// 画面表示に使用する固定String Catalogキーです。
    var localizationKey: String { "maintenance.damage.kind.\(rawValue)" }
}

/// 傷の大きさを固定ローカライズキーへ写像します。
nonisolated extension MaintenanceDamageSize {
    /// 画面表示に使用する固定String Catalogキーです。
    var localizationKey: String { "maintenance.damage.size.\(rawValue)" }
}

/// 傷の原因を固定ローカライズキーへ写像します。
nonisolated extension MaintenanceDamageCause {
    /// 画面表示に使用する固定String Catalogキーです。
    var localizationKey: String { "maintenance.damage.cause.\(rawValue)" }
}

/// 傷の修理状態を固定ローカライズキーへ写像します。
nonisolated extension MaintenanceDamageStatus {
    /// 画面表示に使用する固定String Catalogキーです。
    var localizationKey: String { "maintenance.damage.status.\(rawValue)" }
}
