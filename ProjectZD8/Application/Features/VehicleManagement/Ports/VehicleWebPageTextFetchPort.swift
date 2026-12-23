import Foundation

/// 安全な Web ページ本文テキスト取得の結果を表す値型です。
nonisolated struct VehicleWebPageTextFetchResult: Equatable, Sendable {
    /// HTML タグやスクリプト等を除去して正規化した可視テキスト本文です。
    let text: String
    /// リダイレクト解決後の検証済み HTTPS 最終 URL です。
    let resolvedURL: URL

    /// Web ページテキスト取得結果を生成します。
    ///
    /// 責務: 抽出された可視テキストと、出典復元に使用する検証済み解決後 URL を保持します。
    /// - Parameters:
    ///   - text: 正規化済み可視テキスト本文。
    ///   - resolvedURL: リダイレクト解決後の最終 URL。
    init(text: String, resolvedURL: URL) {
        self.text = text
        self.resolvedURL = resolvedURL
    }
}

/// Web ページテキスト取得で発生しうる、生テキストや機微情報を含まない失敗理由です。
nonisolated enum VehicleWebPageTextFetchError: Error, Equatable, Sendable {
    /// URL 構文が不正です。
    case invalidURL
    /// HTTPS・ポート 443・認証情報なし・公開 IP 等の SSRF 防御検証で拒否されました。
    case ssrfBlocked
    /// `robots.txt` のルールにより取得が禁止されています。
    case disallowedByRobotsTxt
    /// `robots.txt` を取得・検証できないため安全側（fail-closed）で中止しました。
    case robotsTxtUnavailable
    /// リダイレクト回数が許容上限を超過しました。
    case tooManyRedirects
    /// リダイレクト先の Location が不正です。
    case invalidRedirect
    /// 許可されない HTTP ステータスが返却されました。
    case httpStatusError(Int)
    /// 許可対象外の `Content-Type` です。
    case unsupportedContentType
    /// 受信サイズが許容上限を超過しました。
    case responseTooLarge
    /// 応答本文をテキストとしてデコードできませんでした。
    case unreadableTextEncoding
    /// 通信がタイムアウトしました。
    case timedOut
    /// 通信エラーにより取得できませんでした。
    case networkFailed
}

/// SSRF 防御と `robots.txt` 遵守の上で外部 Web ページの可視テキストを取得するポートです。
nonisolated protocol VehicleWebPageTextFetchPort: Sendable {
    /// 指定された HTTPS URL から可視テキストと解決後 URL を取得します。
    ///
    /// 責務: 安全検証と `robots.txt` 確認を通過したページ本文だけを返し、違反・障害時は型付きエラーを送出します。
    /// - Parameter url: 取得対象の Web ページ URL。
    /// - Returns: 可視テキストと解決済み最終 URL を含む取得結果。
    /// - Throws: `VehicleWebPageTextFetchError` またはキャンセル時の `CancellationError`。
    func fetchVisibleText(from url: URL) async throws -> VehicleWebPageTextFetchResult
}
