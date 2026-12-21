import Foundation

/// 傷・損傷の修理状態です。
nonisolated public enum MaintenanceDamageStatus: String, Codable, CaseIterable, Sendable {
    /// 未修理です。
    case unrepaired = "unrepaired"
    /// 修理予定です。
    case repairScheduled = "repair_scheduled"
    /// 修理済みです。
    case repaired = "repaired"
}
