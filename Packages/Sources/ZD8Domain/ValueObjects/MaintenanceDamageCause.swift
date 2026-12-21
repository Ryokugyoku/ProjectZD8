import Foundation

/// 傷・損傷の原因です。
nonisolated public enum MaintenanceDamageCause: String, Codable, CaseIterable, Sendable {
    /// 当て逃げです。
    case hitAndRun = "hit_and_run"
    /// 自損です。
    case selfInflicted = "self_inflicted"
    /// 不明です。
    case unknown = "unknown"
    /// その他です。
    case other = "other"
}
