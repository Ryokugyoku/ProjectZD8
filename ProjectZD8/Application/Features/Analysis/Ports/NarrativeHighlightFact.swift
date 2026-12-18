import Foundation

/// 時刻ジャンプの候補となる決定論的注目イベントの AI 要約入力要素です。
nonisolated struct NarrativeHighlightFact: Equatable, Sendable {
    /// セッション内で一意かつ決定論的なイベント ID です。
    let eventID: String
    /// 実ログ上の正確な観測時刻です。
    let observedAt: Date
    /// イベントの内容を表す安全なラベルです。
    let label: String
    /// 根拠となる実測数値です。
    let value: Double
    /// 数値の単位です。
    let unit: String

    /// 注目イベント入力を生成します。
    ///
    /// 責務: 実測時刻と根拠数値に紐付いたイベント識別情報を AI 要約入力として固定します。
    init(
        eventID: String,
        observedAt: Date,
        label: String,
        value: Double,
        unit: String
    ) {
        self.eventID = eventID
        self.observedAt = observedAt
        self.label = label
        self.value = value
        self.unit = unit
    }
}
