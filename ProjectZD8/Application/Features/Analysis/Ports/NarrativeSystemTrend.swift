import Foundation
import ZD8Domain

/// 車両総括における 5 系統別の代表統計と過去比傾向を表す AI 要約入力要素です。
nonisolated struct NarrativeSystemTrend: Equatable, Sendable {
    /// 対象の観察系統です。
    let system: TelemetryObservationSystem
    /// 系統内で最も代表的な主要指標名（またはキー）です。
    let representativeMetricLabel: String?
    /// 代表指標の数値単位です。
    let representativeUnit: String?
    /// 代表指標の蓄積中央値です。
    let representativeMedian: Double?
    /// 代表指標の蓄積 p95 参考値です。
    let representativeP95: Double?
    /// 代表指標の全期間最大値です。
    let representativeMaximum: Double?
    /// 過去セッション参照群に対する主な乖離方向です。
    let deviationDirection: VehicleTelemetryTrendComparison.DeviationDirection
    /// 乖離の継続性（`.singleSession` / `.persistent` / `.insufficientData`）です。
    let persistence: VehicleTelemetryTrendComparison.Persistence
    /// 系統内の最大絶対乖離度です。
    let maxAbsoluteDeviation: Double?
    /// 系統単位の比較状態です。
    let comparisonStatus: VehicleTelemetryTrendComparison.Status

    /// 系統トレンド入力を生成します。
    ///
    /// 責務: 系統の代表統計・過去比乖離方向・継続性を AI 要約入力として固定します。
    init(
        system: TelemetryObservationSystem,
        representativeMetricLabel: String? = nil,
        representativeUnit: String? = nil,
        representativeMedian: Double? = nil,
        representativeP95: Double? = nil,
        representativeMaximum: Double? = nil,
        deviationDirection: VehicleTelemetryTrendComparison.DeviationDirection,
        persistence: VehicleTelemetryTrendComparison.Persistence,
        maxAbsoluteDeviation: Double? = nil,
        comparisonStatus: VehicleTelemetryTrendComparison.Status
    ) {
        self.system = system
        self.representativeMetricLabel = representativeMetricLabel
        self.representativeUnit = representativeUnit
        self.representativeMedian = representativeMedian
        self.representativeP95 = representativeP95
        self.representativeMaximum = representativeMaximum
        self.deviationDirection = deviationDirection
        self.persistence = persistence
        self.maxAbsoluteDeviation = maxAbsoluteDeviation
        self.comparisonStatus = comparisonStatus
    }
}
