import Foundation

/// メンテナンス状況の残り距離・残り日数を文言の部品へ変換します。
nonisolated enum MaintenanceDueRemainingDescription {
    /// 残り距離の文言を返します。
    ///
    /// 責務: 0より大きければ残り、0以下なら超過のキーと距離の絶対値を返します。
    /// - Parameter status: 対象の状況。
    /// - Returns: 文言の部品。残り距離がなければ nil。
    static func distance(for status: MaintenanceDueStatus) -> MaintenanceDueRemainingText? {
        guard let kilometers = status.remainingKilometers else { return nil }
        let key = kilometers > 0 ? "maintenance.due.remaining_distance" : "maintenance.due.overdue_distance"
        return MaintenanceDueRemainingText(localizationKey: key, kilometers: abs(kilometers), days: nil)
    }

    /// 残り日数の文言を返します。
    ///
    /// 責務: 0より大きければ残り、0以下なら超過のキーと日数の絶対値を返します。
    /// - Parameter status: 対象の状況。
    /// - Returns: 文言の部品。残り日数がなければ nil。
    static func days(for status: MaintenanceDueStatus) -> MaintenanceDueRemainingText? {
        guard let days = status.remainingDays else { return nil }
        let key = days > 0 ? "maintenance.due.remaining_days" : "maintenance.due.overdue_days"
        return MaintenanceDueRemainingText(localizationKey: key, kilometers: nil, days: abs(days))
    }
}
