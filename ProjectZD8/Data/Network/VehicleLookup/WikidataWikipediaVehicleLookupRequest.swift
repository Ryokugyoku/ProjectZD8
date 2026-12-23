import Foundation

/// Wikidata / Wikipedia 車両知識検索のリクエストを表す DTO です。
nonisolated struct WikidataWikipediaVehicleLookupRequest: Sendable, Equatable {
    /// 車種名・メーカー・型式等の検索文字列（クライアント内で PII 除去されます）。
    let query: String
    /// 検索対象言語コード（例: `"ja"`, `"en"`）。
    let languageCode: String
    /// 各ソースあたりの最大取得件数（1〜10 に丸められます）。
    let limit: Int

    /// 検索リクエストを生成します。
    ///
    /// 責務: 検索クエリ・言語コード・取得上限件数を保持します。
    /// - Parameters:
    ///   - query: 検索クエリ。
    ///   - languageCode: ISO 言語コード。既定は `"ja"`。
    ///   - limit: ソースごとの最大件数。既定は `5`。
    init(query: String, languageCode: String = "ja", limit: Int = 5) {
        self.query = query
        self.languageCode = languageCode
        self.limit = limit
    }
}
