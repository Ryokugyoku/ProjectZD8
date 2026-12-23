import Foundation

/// `SafeHTTPWebPageTextFetcher` を Application 層の `VehicleWebPageTextFetchPort` へ適合します。
extension SafeHTTPWebPageTextFetcher: VehicleWebPageTextFetchPort {
    /// 指定された HTTPS URL から可視テキストと解決後 URL を取得します。
    ///
    /// 責務: `SafeHTTPWebPageTextFetcher` の取得結果と失敗理由を Application ポート契約の型へ変換します。
    /// - Parameter url: 取得対象の Web ページ URL。
    /// - Returns: 可視テキストと解決済み最終 URL。
    /// - Throws: `VehicleWebPageTextFetchError` またはキャンセル時の `CancellationError`。
    func fetchVisibleText(from url: URL) async throws -> VehicleWebPageTextFetchResult {
        do {
            let result = try await fetchText(from: url)
            return VehicleWebPageTextFetchResult(text: result.text, resolvedURL: result.finalURL)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as SafeHTTPWebPageFetchError {
            throw Self.mapPortError(error)
        }
    }

    /// 内部ネットワーク層エラーを `VehicleWebPageTextFetchError` へ変換します。
    ///
    /// 責務: SSRF ブロック・`robots.txt`・サイズ超過・MIME 拒否・タイムアウトをポート境界で明示区別します。
    private static func mapPortError(_ error: SafeHTTPWebPageFetchError) -> VehicleWebPageTextFetchError {
        if let mapped = mapValidationOrRobotsError(error) {
            return mapped
        }
        return mapTransferError(error)
    }

    /// URL 検証および `robots.txt` 関連のエラーを変換します。
    ///
    /// 責務: 事前検証系と `robots.txt` 系の失敗を個別のポートエラーへ写像します。
    private static func mapValidationOrRobotsError(
        _ error: SafeHTTPWebPageFetchError
    ) -> VehicleWebPageTextFetchError? {
        switch error {
        case .urlValidationFailed(let reason):
            return reason == .invalidURL ? .invalidURL : .ssrfBlocked
        case .robotsTxtUnavailable:
            return .robotsTxtUnavailable
        case .disallowedByRobotsTxt:
            return .disallowedByRobotsTxt
        case .tooManyRedirects:
            return .tooManyRedirects
        case .invalidRedirect:
            return .invalidRedirect
        default:
            return nil
        }
    }

    /// HTTP 応答およびストリーム転送系のエラーを変換します。
    ///
    /// 責務: ステータス・Content-Type・サイズ超過・デコード・タイムアウト・通信エラーを写像します。
    private static func mapTransferError(_ error: SafeHTTPWebPageFetchError) -> VehicleWebPageTextFetchError {
        switch error {
        case .httpStatusError(let statusCode):
            return .httpStatusError(statusCode)
        case .unsupportedContentType:
            return .unsupportedContentType
        case .responseTooLarge:
            return .responseTooLarge
        case .unreadableTextEncoding:
            return .unreadableTextEncoding
        case .timedOut:
            return .timedOut
        case .networkFailed, .urlValidationFailed, .robotsTxtUnavailable,
             .disallowedByRobotsTxt, .tooManyRedirects, .invalidRedirect:
            return .networkFailed
        }
    }
}
