import Foundation

/// 一方通行の区間1つの判定結果です。
nonisolated public struct OneWayJudgement: Equatable, Sendable {
    /// 判定した区間。
    public let traversal: RoadRegulationTraversal
    /// 判定。
    public let verdict: OneWayVerdict

    /// 各項目を指定して `OneWayJudgement` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        traversal: RoadRegulationTraversal,
        verdict: OneWayVerdict
    ) {
        self.traversal = traversal
        self.verdict = verdict
    }
}
