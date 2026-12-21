import Foundation

/// オーバーホールの1段階を終えた記録です。
nonisolated public struct MaintenanceOverhaulStageCheck: Equatable, Codable, Sendable {
    /// 終えた段階です。
    public let stage: MaintenanceOverhaulStage
    /// 段階を終えた日時です。
    public let completedAt: Date

    /// 段階と完了日時から記録を生成します。
    ///
    /// 責務: 1つの段階の完了を日時つきで表します。
    public init(stage: MaintenanceOverhaulStage, completedAt: Date) {
        self.stage = stage
        self.completedAt = completedAt
    }
}
