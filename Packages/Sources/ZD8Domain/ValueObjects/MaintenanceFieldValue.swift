import Foundation

/// 明細の入力項目1つに入れる値です。
nonisolated public enum MaintenanceFieldValue: Equatable, Codable, Sendable {
    /// 自由入力の文字列です。
    case text(String)
    /// 数値です。
    case number(Double)
    /// 選択肢1つの ID です。
    case choice(String)
    /// 選択肢複数の ID です。
    case choices([String])
    /// 真偽値です。
    case flag(Bool)
}
