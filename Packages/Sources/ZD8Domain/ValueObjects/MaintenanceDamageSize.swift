import Foundation

/// 傷・損傷のおおよその大きさです。
nonisolated public enum MaintenanceDamageSize: String, Codable, CaseIterable, Sendable {
    /// 小です。
    case small = "small"
    /// 中です。
    case medium = "medium"
    /// 大です。
    case large = "large"
}
