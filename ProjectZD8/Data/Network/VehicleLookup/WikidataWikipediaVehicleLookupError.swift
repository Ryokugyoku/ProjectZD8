import Foundation

/// Wikidata / Wikipedia 検索クライアントの失敗理由を表します。
nonisolated enum WikidataWikipediaVehicleLookupError: Error, Sendable, Equatable {
    /// PII 除去後の有効検索クエリが空のため通信を中止しました。
    case emptyQuery
    /// 言語コードの形式が不正です。
    case invalidLanguageCode
    /// URL または解決 IP が SSRF 検証で拒否されました。
    case urlValidationFailed(VehicleLookupURLValidationError)
    /// 外部 API が異常な HTTP ステータスを返しました。
    case httpStatusError(Int)
    /// 応答サイズが上限を超過しました。
    case responseTooLarge
    /// 応答 JSON の解析に失敗しました。
    case decodingFailed
    /// 通信またはリダイレクト失敗により取得できませんでした。
    case networkFailed
}
