import Foundation
import ZD8Domain

/// 自由記述・実施者・店舗名等を完全に除外した、直近整備イベントの構造化要約です。
nonisolated struct NarrativeMaintenanceSummary: Equatable, Sendable {
    /// 軽整備・重整備の区分です。
    let kind: MaintenanceKind
    /// 実施された構造化作業種別の一覧です。
    let workTypes: [MaintenanceWorkType]
    /// 外装損傷記録かを示します。
    let isDamageReport: Bool
    /// 基準日時からの経過日数です。
    let daysSincePerformed: Int
    /// 整備実施時の走行距離（km）です。
    let odometerKilometers: Double?

    /// 安全な整備要約を生成します。
    ///
    /// 責務: `MaintenanceRecord.title` / `notes` / `performer` 等の自由記述を一切含まない構造化情報だけを保持します。
    init(
        kind: MaintenanceKind,
        workTypes: [MaintenanceWorkType],
        isDamageReport: Bool,
        daysSincePerformed: Int,
        odometerKilometers: Double? = nil
    ) {
        self.kind = kind
        self.workTypes = workTypes
        self.isDamageReport = isDamageReport
        self.daysSincePerformed = daysSincePerformed
        self.odometerKilometers = odometerKilometers
    }

    /// ドメインの `VehiclePerformanceProfile.SafeMaintenanceSummary` から変換して生成します。
    ///
    /// 責務: ドメイン層で PII 除外済みの整備要約を Layer 2 入力へ写像します。
    /// - Parameter summary: ドメイン層の安全整備要約。
    init(summary: VehiclePerformanceProfile.SafeMaintenanceSummary) {
        self.init(
            kind: summary.kind,
            workTypes: summary.workTypes,
            isDamageReport: summary.isDamageReport,
            daysSincePerformed: summary.daysSincePerformed,
            odometerKilometers: summary.odometerKilometers
        )
    }
}
