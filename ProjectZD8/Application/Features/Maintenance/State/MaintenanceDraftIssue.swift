import Foundation

/// 保存できない入力の問題です。
nonisolated enum MaintenanceDraftIssue: Equatable, Identifiable, Sendable {
    /// 明細が1件もありません。
    case noWorkItems
    /// 部品も部品名もない明細があります。
    case missingPart(UUID)
    /// 損傷の場所が1か所も選ばれていません。
    case missingDamageLocation
    /// 損傷の種類が選ばれていません。
    case missingDamageKind
    /// 走行距離が負です。
    case negativeOdometer
    /// 費用が負です。
    case negativeCost

    /// 一覧の識別に使う文字列です。
    var id: String {
        switch self {
        case .noWorkItems: "no_work_items"
        case let .missingPart(itemID): "missing_part.\(itemID.uuidString)"
        case .missingDamageLocation: "missing_damage_location"
        case .missingDamageKind: "missing_damage_kind"
        case .negativeOdometer: "negative_odometer"
        case .negativeCost: "negative_cost"
        }
    }

    /// 問題の説明に使うローカライズキーです。
    var localizationKey: String {
        switch self {
        case .noWorkItems: "maintenance.issue.no_work_items"
        case .missingPart: "maintenance.issue.missing_part"
        case .missingDamageLocation: "maintenance.issue.missing_damage_location"
        case .missingDamageKind: "maintenance.issue.missing_damage_kind"
        case .negativeOdometer: "maintenance.issue.negative_odometer"
        case .negativeCost: "maintenance.issue.negative_cost"
        }
    }
}
