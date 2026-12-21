import Foundation

/// 入力項目の入力形式です。
nonisolated public enum MaintenanceFieldKind: Equatable, Sendable {
    /// 自由入力の文字列です。
    case text
    /// 数値です。単位記号があれば添えます。
    case number(unitSymbol: String?)
    /// 選択肢から1つ選びます。
    case choice([MaintenanceFieldOption])
    /// 選択肢から複数選びます。
    case multiChoice([MaintenanceFieldOption])
    /// オン/オフです。
    case flag
}
