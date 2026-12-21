import Foundation
import ZD8Domain

/// オーバーホールの段階の進み具合です。
nonisolated struct MaintenanceOverhaulProgressSummary: Equatable, Sendable {
    /// 終えた段階の数です。
    let completedCount: Int
    /// 段階の総数です。
    let totalCount: Int
    /// 次に行う段階です。全部済みなら nil です。
    let nextStage: MaintenanceOverhaulStage?
}
