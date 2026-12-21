import Foundation

/// matcher が点から点へ持ち越す状態です。外からは読むだけで、更新は matcher が新しい値を作って行います。
nonisolated public struct RoadRegulationMatchState: Equatable, Sendable {
    /// 走り始めの状態です(3つの経路は `pending`)。
    public static let initial = RoadRegulationMatchState(
        heading: .initial,
        speedLimit: RoadRegulationStatusConfirmation(initial: .pending),
        oneWay: RoadRegulationStatusConfirmation(initial: .pending),
        slowDown: RoadRegulationStatusConfirmation(initial: .pending),
        stops: .initial,
        lastUsableMark: nil
    )

    /// 進む向きの推定。
    public let heading: RoadRegulationHeadingState
    /// 最高速度の経路の確定待ち。
    public let speedLimit: RoadRegulationStatusConfirmation<SpeedLimitStatus>
    /// 一方通行の経路の確定待ち。
    public let oneWay: RoadRegulationStatusConfirmation<OneWayChannelStatus>
    /// 徐行の経路の確定待ち。
    public let slowDown: RoadRegulationStatusConfirmation<SlowDownChannelStatus>
    /// 一時停止の追跡。
    public let stops: StopApproachTrackerState
    /// 最後に使えた点の印。まだ無ければ `nil`。
    public let lastUsableMark: RoadRegulationTransitionMark?

    /// 各項目を指定して `RoadRegulationMatchState` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        heading: RoadRegulationHeadingState,
        speedLimit: RoadRegulationStatusConfirmation<SpeedLimitStatus>,
        oneWay: RoadRegulationStatusConfirmation<OneWayChannelStatus>,
        slowDown: RoadRegulationStatusConfirmation<SlowDownChannelStatus>,
        stops: StopApproachTrackerState,
        lastUsableMark: RoadRegulationTransitionMark?
    ) {
        self.heading = heading
        self.speedLimit = speedLimit
        self.oneWay = oneWay
        self.slowDown = slowDown
        self.stops = stops
        self.lastUsableMark = lastUsableMark
    }
}
