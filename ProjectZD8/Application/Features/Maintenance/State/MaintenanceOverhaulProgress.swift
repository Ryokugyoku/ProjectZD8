import Foundation
import ZD8Domain

/// オーバーホールの段階の完了記録の純粋な更新規則です。
nonisolated enum MaintenanceOverhaulProgress {
    /// 1段階の完了を入り切りした記録を返します。
    ///
    /// 責務: あれば外し、なければ渡された日時で足し、結果を段階の順に並べます。
    /// - Parameters:
    ///   - checks: 現在の完了記録。
    ///   - stage: 入り切りする段階。
    ///   - date: 足す時の完了日時。
    /// - Returns: 更新した完了記録。
    static func toggled(
        _ checks: [MaintenanceOverhaulStageCheck],
        stage: MaintenanceOverhaulStage,
        at date: Date
    ) -> [MaintenanceOverhaulStageCheck] {
        var changed = checks
        if changed.contains(where: { $0.stage == stage }) {
            changed.removeAll { $0.stage == stage }
        } else {
            changed.append(MaintenanceOverhaulStageCheck(stage: stage, completedAt: date))
        }
        let order = MaintenanceOverhaulStage.allCases
        return changed.sorted { (order.firstIndex(of: $0.stage) ?? 0) < (order.firstIndex(of: $1.stage) ?? 0) }
    }

    /// 完了数と次の段階を求めます。
    ///
    /// 責務: 段階の順に見て最初の未完了を次の段階とします。
    /// - Parameter checks: 現在の完了記録。
    /// - Returns: 進み具合。
    static func summary(of checks: [MaintenanceOverhaulStageCheck]) -> MaintenanceOverhaulProgressSummary {
        let done = Set(checks.map(\.stage))
        let stages = MaintenanceOverhaulStage.allCases
        return MaintenanceOverhaulProgressSummary(
            completedCount: stages.filter { done.contains($0) }.count,
            totalCount: stages.count,
            nextStage: stages.first { !done.contains($0) }
        )
    }
}
