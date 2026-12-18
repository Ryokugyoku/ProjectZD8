import Foundation

/// AI サマリーから実ログ上の決定論的イベント時刻へワンタップ遷移するための提案項目です。
nonisolated struct NarrativeJumpSuggestion: Equatable, Identifiable, Sendable {
    /// 入力 `highlightEvents` に実在することが検証されたイベント ID です。
    let eventID: String
    /// Layer 1 の実測時刻で上書き還元された正確な観測時刻です。
    let observedAt: Date
    /// ジャンプチップの簡潔な見出しです。
    let title: String
    /// ジャンプ時に参照すべき根拠の補足説明です。
    let detail: String

    /// `Identifiable` が使用するイベント識別子です。
    var id: String { eventID }

    /// 時刻ジャンプ提案を生成します。
    ///
    /// 責務: 実在イベント ID と正確な観測時刻に結び付いたジャンプ案内を保持します。
    init(
        eventID: String,
        observedAt: Date,
        title: String,
        detail: String
    ) {
        self.eventID = eventID
        self.observedAt = observedAt
        self.title = title
        self.detail = detail
    }
}
