import Foundation

/// 安全 HTTP Web ページ取得の成功結果を表す DTO です。
nonisolated struct SafeHTTPWebPageTextResult: Sendable, Equatable {
    /// リダイレクト解決後の最終 URL。
    let finalURL: URL
    /// 許可リストを通過し小文字正規化された MIME タイプ。
    let contentType: String
    /// 抽出および空白正規化された可視テキスト本文。
    let text: String
    /// ストリーミングで実測した受信バイト数。
    let receivedByteCount: Int
}
