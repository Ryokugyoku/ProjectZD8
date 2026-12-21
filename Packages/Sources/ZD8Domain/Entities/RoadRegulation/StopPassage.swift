import Foundation

/// 一時停止の停止点へ接近して到達した1回の通過です。
nonisolated public struct StopPassage: Equatable, Sendable {
    /// 一時停止の規制と進入方向。
    public let key: StopApproachKey
    /// 接近を始めた点。
    public let approachStarted: RoadRegulationTransitionMark
    /// 到達した点(空白で打ち切った時は最後に使えた点)。
    public let reached: RoadRegulationTransitionMark
    /// 条件の判定(`applies` または `unknown`)。
    public let applicability: RegulationApplicability
    /// 記録の空白で到達扱いにしたか。
    public let interruptedByGap: Bool

    /// 各項目を指定して `StopPassage` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        key: StopApproachKey,
        approachStarted: RoadRegulationTransitionMark,
        reached: RoadRegulationTransitionMark,
        applicability: RegulationApplicability,
        interruptedByGap: Bool
    ) {
        self.key = key
        self.approachStarted = approachStarted
        self.reached = reached
        self.applicability = applicability
        self.interruptedByGap = interruptedByGap
    }
}
