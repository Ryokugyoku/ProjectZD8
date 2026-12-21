import Foundation

/// いま乗っている規制(確定済みの状態)です。
nonisolated public struct RoadRegulationPosition: Equatable, Sendable {
    /// 最高速度の経路。
    public let speedLimit: SpeedLimitStatus
    /// 一方通行の経路。
    public let oneWay: OneWayChannelStatus
    /// 徐行の経路。
    public let slowDown: SlowDownChannelStatus
    /// 進行中の一時停止への接近。
    public let activeStopApproaches: [StopApproachKey]

    /// 各項目を指定して `RoadRegulationPosition` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        speedLimit: SpeedLimitStatus,
        oneWay: OneWayChannelStatus,
        slowDown: SlowDownChannelStatus,
        activeStopApproaches: [StopApproachKey]
    ) {
        self.speedLimit = speedLimit
        self.oneWay = oneWay
        self.slowDown = slowDown
        self.activeStopApproaches = activeStopApproaches
    }
}
