import Foundation

/// 整備記録の進行状態です。
nonisolated public enum MaintenanceRecordStatus: String, Equatable, Codable, CaseIterable, Sendable {
    /// 作業が完了しています。
    case completed
    /// 作業の途中です。
    case inProgress
}
