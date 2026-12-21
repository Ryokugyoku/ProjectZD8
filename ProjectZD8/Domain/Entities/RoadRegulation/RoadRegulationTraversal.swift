import Foundation

/// 1つの経路で同じ状態が続いた区間の通過です。
nonisolated public struct RoadRegulationTraversal: Equatable, Sendable {
    /// 区間の状態。
    public let status: RoadRegulationTraversalStatus
    /// 区間の最初の点。
    public let start: RoadRegulationTransitionMark
    /// 区間の最後の点。
    public let end: RoadRegulationTransitionMark
    /// 区間が終わった理由。
    public let endReason: RoadRegulationTraversalEndReason

    /// 各項目を指定して `RoadRegulationTraversal` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        status: RoadRegulationTraversalStatus,
        start: RoadRegulationTransitionMark,
        end: RoadRegulationTransitionMark,
        endReason: RoadRegulationTraversalEndReason
    ) {
        self.status = status
        self.start = start
        self.end = end
        self.endReason = endReason
    }
}
