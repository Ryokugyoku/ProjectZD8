import Foundation

/// Wikidata / Wikipedia 車両知識検索の統合結果を表す DTO です。
nonisolated struct WikidataWikipediaVehicleLookupResult: Sendable, Equatable {
    /// PII フィルタ適用後の実際に送信された検索クエリ。
    let sanitizedQuery: String
    /// 出典 URL 付き候補一覧。
    let candidates: [WikidataWikipediaVehicleCandidate]
}
