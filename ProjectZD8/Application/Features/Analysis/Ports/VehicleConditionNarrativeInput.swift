import Foundation
import ZD8Domain

/// 車両コンディション総括 AI サマリー生成へ渡す、PII・自由記述・生位置情報を遮断した安全な入力 DTO です。
nonisolated struct VehicleConditionNarrativeInput: Equatable, Sendable {
    /// `VehiclePowertrainKind` と `VehicleEnergySource` の一般分類のみを表す車両区分ラベルです。
    let vehicleClassificationLabel: String
    /// 適用されている走行環境条件フィルタです。
    let environmentFilter: EnvironmentConditionFilter
    /// 比較評価の対象となった有効セッション件数です。
    let evaluatedSessionCount: Int
    /// ローカル Raw 未保持（`.removed` / `.empty`）により比較母数から除外したセッション件数です。
    let locallyMissingSessionCount: Int
    /// 5 系統別および全体の PID 取得カバレッジ要約です。
    let coverageSummary: NarrativeCoverageSummary
    /// 5 系統ごとの代表統計・過去比乖離方向・継続性一覧です。
    let systemTrends: [NarrativeSystemTrend]
    /// 1〜2 行要約用の数値環境要約です。
    let environmentHeadline: NarrativeEnvironmentHeadline?
    /// 自由記述を除外した直近整備イベントの構造化要約一覧です。
    let recentMaintenanceEvents: [NarrativeMaintenanceSummary]
    /// 単純算術平均を排した非隠蔽総合変化スコアです（比較不能時は `nil`）。
    let overallChangeScore: Double?
    /// 全体の継続性区分です。
    let overallPersistence: VehicleTelemetryTrendComparison.Persistence
    /// カバレッジと参照件数に基づく信頼度（0.0〜1.0）です。
    let dataConfidence: Double

    /// 車両コンディション総括 AI サマリー入力を生成します。
    ///
    /// 責務: 車両名称・メモ・VIN・整備自由記述・座標等を完全に遮断した比較統計と構造化整備情報のみを保持します。
    init(
        vehicleClassificationLabel: String,
        environmentFilter: EnvironmentConditionFilter,
        evaluatedSessionCount: Int,
        locallyMissingSessionCount: Int,
        coverageSummary: NarrativeCoverageSummary,
        systemTrends: [NarrativeSystemTrend],
        environmentHeadline: NarrativeEnvironmentHeadline? = nil,
        recentMaintenanceEvents: [NarrativeMaintenanceSummary] = [],
        overallChangeScore: Double? = nil,
        overallPersistence: VehicleTelemetryTrendComparison.Persistence = .insufficientData,
        dataConfidence: Double = 0
    ) {
        self.vehicleClassificationLabel = vehicleClassificationLabel
        self.environmentFilter = environmentFilter
        self.evaluatedSessionCount = evaluatedSessionCount
        self.locallyMissingSessionCount = locallyMissingSessionCount
        self.coverageSummary = coverageSummary
        self.systemTrends = systemTrends
        self.environmentHeadline = environmentHeadline
        self.recentMaintenanceEvents = recentMaintenanceEvents
        self.overallChangeScore = overallChangeScore
        self.overallPersistence = overallPersistence
        self.dataConfidence = dataConfidence
    }
}
