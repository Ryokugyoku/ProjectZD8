import Foundation

/// 一時停止の追跡の状態(進行中の接近と、再び検出してよくなるまでの待ち)です。
nonisolated public struct StopApproachTrackerState: Equatable, Sendable {
    /// 進行中の1つの接近です。
    nonisolated public struct ActiveApproach: Equatable, Sendable {
        /// 接近を始めた点。
        public let started: RoadRegulationTransitionMark
        /// 開始時の条件の判定(`applies` または `unknown`)。
        public let applicability: RegulationApplicability
        /// 一時停止の停止点(空白で打ち切った後の再検出の待ちに使う)。
        public let stopCoordinate: GeoCoordinate

        /// 各項目を指定して `ActiveApproach` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            started: RoadRegulationTransitionMark,
            applicability: RegulationApplicability,
            stopCoordinate: GeoCoordinate
        ) {
            self.started = started
            self.applicability = applicability
            self.stopCoordinate = stopCoordinate
        }
    }

    /// 進行中の接近も待ちも無い状態です。
    public static let initial = StopApproachTrackerState(activeApproaches: [:], rearmWaitingStops: [:])

    /// 進行中の接近。
    public let activeApproaches: [StopApproachKey: ActiveApproach]
    /// 到達済みで再び検出するのを待つ一時停止と、その停止点。
    public let rearmWaitingStops: [RoadRegulationID: GeoCoordinate]

    /// 各項目を指定して `StopApproachTrackerState` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        activeApproaches: [StopApproachKey: ActiveApproach],
        rearmWaitingStops: [RoadRegulationID: GeoCoordinate]
    ) {
        self.activeApproaches = activeApproaches
        self.rearmWaitingStops = rearmWaitingStops
    }

    /// 進行中の接近と、接近を始めた点です。
    public var approachStarts: [StopApproachKey: RoadRegulationTransitionMark] {
        activeApproaches.mapValues(\.started)
    }

    /// 進行中の接近の、開始時の条件の判定(`applies` または `unknown`)です。
    public var approachApplicabilities: [StopApproachKey: RegulationApplicability] {
        activeApproaches.mapValues(\.applicability)
    }

    /// 進行中の接近を、規制の行 ID と進入方向の添字の昇順で並べたものです。
    public var activeApproachKeys: [StopApproachKey] {
        activeApproaches.keys.sorted { ($0.regulationID.rawValue, $0.approachIndex) < ($1.regulationID.rawValue, $1.approachIndex) }
    }
}
