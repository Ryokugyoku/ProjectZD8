import Foundation

/// 1回の走行の規制の判定結果です。
nonisolated public struct SessionRoadRegulationReport: Equatable, Sendable {
    /// 最高速度の判定。
    public let speedLimit: [SpeedLimitJudgement]
    /// 一時停止の判定。
    public let stops: [StopJudgement]
    /// 一方通行の判定。
    public let oneWay: [OneWayJudgement]
    /// 徐行の判定。
    public let slowDown: [SlowDownJudgement]
    /// 最高速度の集計。
    public let speedLimitTally: RoadRegulationKindTally
    /// 一時停止の集計。
    public let stopTally: RoadRegulationKindTally
    /// 一方通行の集計。
    public let oneWayTally: RoadRegulationKindTally
    /// 徐行の集計。
    public let slowDownTally: RoadRegulationKindTally
    /// 入力の範囲と質。
    public let coverage: RoadRegulationEvaluationCoverage

    /// 各項目を指定して `SessionRoadRegulationReport` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        speedLimit: [SpeedLimitJudgement],
        stops: [StopJudgement],
        oneWay: [OneWayJudgement],
        slowDown: [SlowDownJudgement],
        speedLimitTally: RoadRegulationKindTally,
        stopTally: RoadRegulationKindTally,
        oneWayTally: RoadRegulationKindTally,
        slowDownTally: RoadRegulationKindTally,
        coverage: RoadRegulationEvaluationCoverage
    ) {
        self.speedLimit = speedLimit
        self.stops = stops
        self.oneWay = oneWay
        self.slowDown = slowDown
        self.speedLimitTally = speedLimitTally
        self.stopTally = stopTally
        self.oneWayTally = oneWayTally
        self.slowDownTally = slowDownTally
        self.coverage = coverage
    }
}
