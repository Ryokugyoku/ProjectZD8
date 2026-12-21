import Foundation

/// 段階締めの1段階です。トルクで締める段階か、角度で回す段階のどちらかです。
nonisolated public enum MaintenanceTighteningStep: Equatable, Codable, Sendable {
    /// 指定のトルク(N·m)で締める段階です。
    case torque(newtonMeters: Double)
    /// 指定の角度(度)だけ回す段階です。
    case angle(degrees: Double)
}
