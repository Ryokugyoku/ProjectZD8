import Foundation

/// 車両検索クエリから PII・個体識別子を取り除き、安全な車種・型式トークンのみを残すフィルタです。
nonisolated enum VehicleLookupQueryPIIFilter {
    private static let piiPatterns: [NSRegularExpression] = [
        // メールアドレス
        #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#,
        // 17 桁 VIN（I/O/Q 除外、少なくとも 1 桁の数字を含む）
        #"(?i)(?<![A-HJ-NPR-Z0-9])(?=[A-HJ-NPR-Z0-9]*\d)[A-HJ-NPR-Z0-9]{17}(?![A-HJ-NPR-Z0-9])"#,
        // 日本のナンバープレート表記（地名 + 分類番号 + ひらがな + 一連番号）
        #"[\p{Han}\p{Hiragana}\p{Katakana}]{1,4}[\s　]*\d{2,3}[A-Za-z]?[\s　]*[ぁ-ん][\s　]*(?:[・･.]*\d{1,2}-\d{2}|[・･.]*\d{1,4})"#,
        // 日本の車台番号（例: ZD8-012345, E-BNR32-012345, 3BA-ZD8-012345）※ 3BA-ZD8 等の型式は保持
        #"(?i)(?<![A-Za-z0-9-])[A-Za-z0-9]{1,8}(?:-[A-Za-z0-9]{2,8})?-\d{6,8}(?![A-Za-z0-9-])"#,
        // 国際電話番号（+国番号）
        #"(?<!\d)\+\d{1,3}[-\s.]?\(?\d{1,4}\)?[-\s.]?\d{1,4}[-\s.]?\d{3,4}(?!\d)"#,
        // 国内ハイフン・空白区切り電話番号
        #"(?<![A-Za-z0-9-])0\d{1,3}[-\s]\d{1,4}[-\s]\d{3,4}(?![A-Za-z0-9-])"#,
        // 国内連続桁電話番号（10〜11 桁）
        #"(?<![A-Za-z0-9-])0\d{9,10}(?![A-Za-z0-9-])"#,
        // 北米形式電話番号
        #"(?<![A-Za-z0-9-])\(?\d{3}\)?[-\s.]\d{3}[-\s.]\d{4}(?![A-Za-z0-9-])"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    /// 検索入力から VIN・メールアドレス・電話番号・ナンバープレート・車台番号を除去します。
    ///
    /// 責務: 個体識別子のみを取り除き、`3BA-ZD8`・`DBA-ZN6`・`ZN8` 等の車種・型式トークンを保持して空白正規化します。
    /// - Parameter query: ユーザー入力由来の生クエリ文字列。
    /// - Returns: PII を除去し空白を正規化した検索文字列。有効トークンが残らない場合は空文字。
    static func sanitize(_ query: String) -> String {
        var working = query.replacingOccurrences(of: "\u{3000}", with: " ")
        for regex in piiPatterns {
            let range = NSRange(working.startIndex..<working.endIndex, in: working)
            working = regex.stringByReplacingMatches(in: working, range: range, withTemplate: " ")
        }
        return working
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map(String.init)
            .joined(separator: " ")
    }
}
