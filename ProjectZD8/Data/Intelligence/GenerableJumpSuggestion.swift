#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// Apple `FoundationModels` の構造化出力として生成される時刻ジャンプ提案項目です。
@Generable(description: "入力された highlightEvents に実在するイベントIDを参照した時刻ジャンプ提案")
nonisolated struct GenerableJumpSuggestion: Equatable, Sendable {
    /// 入力 `highlightEvents` に実在する `eventID` です。
    @Guide(description: "入力の highlightEvents に含まれる eventID と完全一致する文字列。存在しないIDを創作しないこと。")
    var eventID: String

    /// ジャンプチップに表示する短い見出しです。
    @Guide(description: "ジャンプ先の内容を端的に示す短い見出し。")
    var title: String

    /// ジャンプ先の根拠を補足する説明です。
    @Guide(description: "提示された実測数値と時刻に基づく簡潔な補足説明。")
    var detail: String
}
#endif
