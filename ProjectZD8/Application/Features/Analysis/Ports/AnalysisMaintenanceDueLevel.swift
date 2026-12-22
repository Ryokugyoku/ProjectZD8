import Foundation

/// `Analysis` 層で使用する整備次回目安の余裕段階 DTO です。
nonisolated enum AnalysisMaintenanceDueLevel: String, Codable, Equatable, Hashable, Sendable {
    /// 設定目安を超過しています。
    case overdue
    /// 設定目安に接近しています。
    case soon
    /// 設定目安まで余裕があります。
    case ok

    /// 並び替え用の優先度順位（小さいほど要確認）です。
    var sortRank: Int {
        switch self {
        case .overdue: 0
        case .soon: 1
        case .ok: 2
        }
    }

    /// 表示用のローカライズキーです。
    var localizationKey: String {
        switch self {
        case .overdue: "maintenance.due.overdue"
        case .soon: "maintenance.due.soon"
        case .ok: "maintenance.due.ok"
        }
    }
}
