import Foundation

/// 安全性検証（禁止表現検査および実在イベント時刻還元）を通過した AI 要約結果です。
nonisolated struct SessionAnalysisNarrative: Equatable, Sendable {
    /// 1 行で全体傾向を示す見出し文です。
    let headline: String
    /// 観察事実に基づく簡潔な要約本文です。
    let summary: String
    /// 走行スタイルや負荷・速度帯の観察メモです。
    let drivingBehaviorNote: String
    /// 注目すべき観察観点の箇条書き一覧です。
    let attentionViewpoints: [String]
    /// 入力に実在するイベント ID へ紐付け直された時刻ジャンプ提案一覧です。
    let jumpSuggestions: [NarrativeJumpSuggestion]
    /// サマリー生成が完了した日時です。
    let generatedAt: Date

    /// 検証済み AI サマリーを生成します。
    ///
    /// 責務: 禁止表現検査および時刻整合検証済みの要約コンテンツを確定値として保持します。
    init(
        headline: String,
        summary: String,
        drivingBehaviorNote: String,
        attentionViewpoints: [String],
        jumpSuggestions: [NarrativeJumpSuggestion],
        generatedAt: Date
    ) {
        self.headline = headline
        self.summary = summary
        self.drivingBehaviorNote = drivingBehaviorNote
        self.attentionViewpoints = attentionViewpoints
        self.jumpSuggestions = jumpSuggestions
        self.generatedAt = generatedAt
    }
}
