import Foundation

/// 一時停止の通過1回の判定結果です。
nonisolated public struct StopJudgement: Equatable, Sendable {
    /// 判定した通過。
    public let passage: StopPassage
    /// 判定。
    public let verdict: StopVerdict

    /// 各項目を指定して `StopJudgement` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        passage: StopPassage,
        verdict: StopVerdict
    ) {
        self.passage = passage
        self.verdict = verdict
    }
}
