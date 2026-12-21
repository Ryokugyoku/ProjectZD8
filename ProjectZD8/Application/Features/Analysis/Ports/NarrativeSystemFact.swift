import Foundation
import ZD8Domain

/// 単一系統の主要指標に関する統計値（中央値・p95・最大値）を表す AI 要約入力要素です。
nonisolated struct NarrativeSystemFact: Equatable, Sendable {
    /// 所属する観察系統です。
    let system: TelemetryObservationSystem
    /// 指標の安全な識別・表示ラベルです。
    let pidLabel: String
    /// 数値の単位です。
    let unit: String
    /// 観測値の中央値（p50）です。
    let median: Double
    /// 観測値の 95 パーセンタイル値です。
    let p95: Double
    /// 観測値の最大値です。
    let maximum: Double
    /// 過去比較がある場合の乖離方向です。
    let deviationDirection: VehicleTelemetryTrendComparison.DeviationDirection?

    /// 単一指標の事実要約を生成します。
    ///
    /// 責務: 観察済み数値統計と単位を AI 入力用の安全な構造体へまとめます。
    init(
        system: TelemetryObservationSystem,
        pidLabel: String,
        unit: String,
        median: Double,
        p95: Double,
        maximum: Double,
        deviationDirection: VehicleTelemetryTrendComparison.DeviationDirection? = nil
    ) {
        self.system = system
        self.pidLabel = pidLabel
        self.unit = unit
        self.median = median
        self.p95 = p95
        self.maximum = maximum
        self.deviationDirection = deviationDirection
    }
}
