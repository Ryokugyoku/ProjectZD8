import Foundation

/// HTML 文書から表示用本文テキストを安全に抽出する抽出器です（生 HTML や抽出本文は一切ログ出力しません）。
nonisolated enum HTMLVisibleTextExtractor {
    private static let hiddenBlockRegex = try? NSRegularExpression(
        pattern: #"(?is)<(script|style|noscript)\b[^>]*>.*?</\1\s*>"#
    )
    private static let unclosedHiddenBlockRegex = try? NSRegularExpression(
        pattern: #"(?is)<(script|style|noscript)\b[^>]*>.*"#
    )
    private static let commentRegex = try? NSRegularExpression(pattern: #"(?s)<!--.*?-->"#)
    private static let unclosedCommentRegex = try? NSRegularExpression(pattern: #"(?s)<!--.*"#)
    private static let blockTagRegex = try? NSRegularExpression(
        pattern: #"(?i)</?(?:br|p|div|li|tr|td|th|h[1-6]|section|article|header|footer|nav|aside|main|blockquote|pre|hr|dt|dd|option)\b[^>]*>"#
    )
    private static let anyTagRegex = try? NSRegularExpression(pattern: #"<[^>]+>"#)
    private static let entityRegex = try? NSRegularExpression(
        pattern: #"&(?:amp|lt|gt|quot|apos|nbsp|#\d+|#[xX][0-9a-fA-F]+);"#
    )

    /// HTML 文字列から可視本文を抽出し、空白・改行を正規化して返します。
    ///
    /// 責務: 非表示ブロック・コメント・タグを除去し、HTML エンティティをデコードして空白正規化済み本文を返します。
    /// - Parameter html: 入力 HTML 文字列。
    /// - Returns: 抽出および正規化された本文文字列。
    static func extract(from html: String) -> String {
        guard !html.isEmpty else { return "" }
        var working = html
        working = replaceMatches(of: hiddenBlockRegex, in: working, with: " ")
        working = replaceMatches(of: commentRegex, in: working, with: " ")
        working = replaceMatches(of: unclosedHiddenBlockRegex, in: working, with: " ")
        working = replaceMatches(of: unclosedCommentRegex, in: working, with: " ")
        working = replaceMatches(of: blockTagRegex, in: working, with: "\n")
        working = replaceMatches(of: anyTagRegex, in: working, with: "")
        working = decodeEntities(in: working)
        return normalizeWhitespace(in: working)
    }

    /// テキストの連続空白と連続改行を正規化します。
    ///
    /// 責務: 水平空白を単一スペースにまとめ、空行と前後余白を取り除きます。
    /// - Parameter text: 正規化対象のテキスト。
    /// - Returns: 正規化後のテキスト。
    static func normalizeWhitespace(in text: String) -> String {
        let unified = text
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = unified.split(separator: "\n", omittingEmptySubsequences: true)
        var cleanedLines: [String] = []
        cleanedLines.reserveCapacity(lines.count)
        for line in lines {
            let collapsed = collapseHorizontalSpaces(String(line))
            if !collapsed.isEmpty {
                cleanedLines.append(collapsed)
            }
        }
        return cleanedLines.joined(separator: "\n")
    }

    /// 1 行内の連続する水平空白を 1 つの半角スペースへ正規化し、両端をトリムします。
    ///
    /// 責務: タブや連続空白を単一スペースへ圧縮します。
    private static func collapseHorizontalSpaces(_ line: String) -> String {
        var result = ""
        result.reserveCapacity(line.count)
        var previousWasSpace = false
        for character in line {
            if character.isWhitespace {
                if !previousWasSpace, !result.isEmpty {
                    result.append(" ")
                    previousWasSpace = true
                }
            } else {
                result.append(character)
                previousWasSpace = false
            }
        }
        if result.last == " " {
            result.removeLast()
        }
        return result
    }

    /// 正規表現の一致箇所を指定文字列で置換します。
    ///
    /// 責務: 共通の `NSRegularExpression` 置換処理を提供します。
    private static func replaceMatches(
        of regex: NSRegularExpression?,
        in text: String,
        with template: String
    ) -> String {
        guard let regex else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    /// 主要名前付きエンティティおよび数値文字参照を 1 パスでデコードします。
    ///
    /// 責務: `&amp;lt;` の二重デコードを防ぎつつ主要エンティティと `&#...;` / `&#x...;` を復元します。
    private static func decodeEntities(in text: String) -> String {
        guard let entityRegex else { return text }
        let nsText = text as NSString
        let matches = entityRegex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else { return text }

        var result = ""
        result.reserveCapacity(text.count)
        var cursor = 0
        for match in matches {
            let range = match.range
            if range.location > cursor {
                result.append(nsText.substring(with: NSRange(location: cursor, length: range.location - cursor)))
            }
            let token = nsText.substring(with: range)
            result.append(decodeSingleEntity(token))
            cursor = range.location + range.length
        }
        if cursor < nsText.length {
            result.append(nsText.substring(from: cursor))
        }
        return result
    }

    /// 単一の HTML エンティティトークンをデコードします。
    ///
    /// 責務: 名前付きエンティティおよび 10 進・16 進数値文字参照を文字へ変換します。
    private static func decodeSingleEntity(_ token: String) -> String {
        switch token {
        case "&amp;": return "&"
        case "&lt;": return "<"
        case "&gt;": return ">"
        case "&quot;": return "\""
        case "&apos;": return "'"
        case "&nbsp;": return " "
        default:
            return decodeNumericEntity(token) ?? token
        }
    }

    /// `&#123;` および `&#x1A;` 形式の数値文字参照をデコードします。
    ///
    /// 責務: 有効な Unicode スカラ値（制御文字の NULL 等を除く）のみ文字列化します。
    private static func decodeNumericEntity(_ token: String) -> String? {
        guard token.hasPrefix("&#"), token.hasSuffix(";") else { return nil }
        let body = token.dropFirst(2).dropLast()
        let codePoint: UInt32?
        if body.hasPrefix("x") || body.hasPrefix("X") {
            codePoint = UInt32(body.dropFirst(), radix: 16)
        } else {
            codePoint = UInt32(body, radix: 10)
        }
        guard let value = codePoint, value > 0, let scalar = UnicodeScalar(value) else {
            return nil
        }
        return String(scalar)
    }
}
