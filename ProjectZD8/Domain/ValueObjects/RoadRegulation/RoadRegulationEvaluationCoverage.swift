import Foundation

/// 判定に使った入力の範囲と質です。
nonisolated public struct RoadRegulationEvaluationCoverage: Equatable, Sendable {
    /// 選んだ時刻の軸。
    public let timeAxis: RoadRegulationTimeAxis
    /// 使った軌跡の点数。
    public let trackPointCount: Int
    /// 精度などで捨てた点数。
    public let droppedPointCount: Int
    /// 車速の記録があったか。
    public let hasVehicleSpeed: Bool
    /// 使った規制データの版。
    public let datasets: [RoadRegulationDatasetReference]

    /// 各項目を指定して `RoadRegulationEvaluationCoverage` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        timeAxis: RoadRegulationTimeAxis,
        trackPointCount: Int,
        droppedPointCount: Int,
        hasVehicleSpeed: Bool,
        datasets: [RoadRegulationDatasetReference]
    ) {
        self.timeAxis = timeAxis
        self.trackPointCount = trackPointCount
        self.droppedPointCount = droppedPointCount
        self.hasVehicleSpeed = hasVehicleSpeed
        self.datasets = datasets
    }
}
