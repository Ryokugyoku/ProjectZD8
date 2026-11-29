import Foundation

/// 部品ごとの次回目安に対する余裕の段階です。
nonisolated enum MaintenanceDueLevel: Equatable, Sendable {
    /// 期限を過ぎています。
    case overdue
    /// 期限が近づいています。
    case soon
    /// 余裕があります。
    case ok

    /// 並び順に使う値です。小さいほど急ぎます。
    var sortRank: Int {
        switch self {
        case .overdue: 0
        case .soon: 1
        case .ok: 2
        }
    }

    /// 段階の表示に使うローカライズキーです。
    var localizationKey: String {
        switch self {
        case .overdue: "maintenance.due.overdue"
        case .soon: "maintenance.due.soon"
        case .ok: "maintenance.due.ok"
        }
    }
}
