import Foundation

/// 安全 HTTP Web ページ取得で発生するエラーを表します。
nonisolated enum SafeHTTPWebPageFetchError: Error, Sendable, Equatable {
    /// SSRF 対策の URL または IP 検証に失敗しました。
    case urlValidationFailed(VehicleLookupURLValidationError)
    /// `robots.txt` の取得・確認に失敗したため安全側（fail-closed）で取得を中止しました。
    case robotsTxtUnavailable
    /// `robots.txt` のルールにより対象 URL の取得が禁止されています。
    case disallowedByRobotsTxt
    /// リダイレクト回数が上限を超過しました。
    case tooManyRedirects
    /// リダイレクト先の `Location` ヘッダが欠落しているか不正な URL です。
    case invalidRedirect
    /// 対象ページが許可されない HTTP ステータスコードを返しました。
    case httpStatusError(Int)
    /// `Content-Type` が許可リスト（`text/html`, `application/xhtml+xml`, `text/plain`）外です。
    case unsupportedContentType
    /// 実受信バイト数が上限を超過したため即座に打ち切りました。
    case responseTooLarge
    /// 応答ボディをテキストとしてデコードできませんでした。
    case unreadableTextEncoding
    /// 通信がタイムアウトしました。
    case timedOut
    /// 通信またはタイムアウト以外のネットワーク失敗により取得できませんでした。
    case networkFailed
}
