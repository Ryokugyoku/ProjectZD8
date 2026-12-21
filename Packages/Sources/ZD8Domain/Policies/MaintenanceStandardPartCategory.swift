import Foundation

/// 標準カタログの部品を、選べる作業の型の組み合わせで分類したものです。
nonisolated enum MaintenanceStandardPartCategory: Sendable {
    /// 消耗品です。
    case consumable
    /// 機能部品です。
    case functional
    /// 内部部品です。
    case internalPart
    /// ユニットです。
    case unit
    /// 作業そのものを記録する対象です。
    case service
    /// 後付けの取付品です。
    case attachment
    /// 各領域の「その他」です。
    case other

    /// 分類に対応する作業の型を、表示順で返します。
    var workTypes: [MaintenanceWorkType] {
        switch self {
        case .consumable: [.periodicReplacement, .inspection, .partReplacement]
        case .functional: [.inspection, .partReplacement, .overhaul, .installation, .troubleshooting]
        case .internalPart: [.inspection, .partReplacement]
        case .unit: [.inspection, .partReplacement, .unitSwap, .overhaul, .troubleshooting]
        case .service: [.inspection, .periodicReplacement]
        case .attachment: [.installation, .inspection, .partReplacement, .troubleshooting]
        case .other: MaintenanceWorkType.allCases
        }
    }
}
