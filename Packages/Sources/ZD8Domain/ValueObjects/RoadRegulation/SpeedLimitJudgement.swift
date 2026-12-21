import Foundation

/// 最高速度の区間1つの判定結果です。
nonisolated public struct SpeedLimitJudgement: Equatable, Sendable {
    /// 判定した区間。
    public let traversal: RoadRegulationTraversal
    /// 制限速度(km/h)。規制に乗っていなければ `nil`。
    public let limitKph: Int?
    /// 判定。
    public let verdict: SpeedLimitVerdict

    /// 各項目を指定して `SpeedLimitJudgement` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        traversal: RoadRegulationTraversal,
        limitKph: Int?,
        verdict: SpeedLimitVerdict
    ) {
        self.traversal = traversal
        self.limitKph = limitKph
        self.verdict = verdict
    }
}
