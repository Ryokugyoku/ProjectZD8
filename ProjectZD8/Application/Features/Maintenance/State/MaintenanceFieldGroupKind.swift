import Foundation

/// 明細の入力欄をまとめる区分です。
nonisolated enum MaintenanceFieldGroupKind: Equatable, Sendable {
    /// 部品固有の項目です。
    case part
    /// 作業の型が足す項目です。
    case workType
    /// 全部品に共通の項目です。
    case common
    /// カタログにない値だけを持つ項目です。
    case other

    /// 区分の見出しに使うローカライズキーです。
    var localizationKey: String {
        switch self {
        case .part: "maintenance.field_group.part"
        case .workType: "maintenance.field_group.work_type"
        case .common: "maintenance.field_group.common"
        case .other: "maintenance.field_group.other"
        }
    }
}
