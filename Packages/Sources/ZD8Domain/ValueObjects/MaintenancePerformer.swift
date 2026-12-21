import Foundation

/// 整備を実施した人または店です。
nonisolated public enum MaintenancePerformer: Equatable, Codable, Sendable {
    /// 自分で実施しました。
    case selfService
    /// 店舗や業者に依頼しました。
    case shop(name: String)
}
