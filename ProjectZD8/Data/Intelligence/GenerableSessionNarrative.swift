#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// Apple `FoundationModels` の構造化出力として生成される安全制約付きサマリーです。
@Generable(description: "決定論的テレメトリ観察事実のみに基づく安全な車両分析サマリー")
nonisolated struct GenerableSessionNarrative: Equatable, Sendable {
    /// 全体傾向を 1 行で要約する見出しです。
    @Guide(description: "全体傾向を1行で示す見出し。故障断定・健康度(%)・残存寿命・修理処方を含めないこと。")
    var headline: String

    /// 観察された数値・カバレッジ・比較事実に限定した要約本文です。
    @Guide(description: "提示された数値・カバレッジ・比較傾向のみを参照した簡潔な要約本文。数値を創作しないこと。")
    var summary: String

    /// 走行スタイルや負荷・環境に関する客観的な観察メモです。
    @Guide(description: "走行タイプ・速度や負荷の観察事実・環境数値要約に基づく客観的なメモ。")
    var drivingBehaviorNote: String

    /// 注目すべき観察観点の箇条書き一覧です。
    @Guide(description: "注目すべき観察観点の箇条書き（最大4件）。故障診断や部品交換推奨を含めないこと。")
    var attentionViewpoints: [String]

    /// 実在する注目イベントへ紐付ける時刻ジャンプ提案一覧です。
    @Guide(description: "入力 highlightEvents に実在する eventID のみを使った提案（最大3件）。車両総括時は空配列にすること。")
    var jumpSuggestions: [GenerableJumpSuggestion]
}
#endif
