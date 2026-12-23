import Foundation

/// 車両検索クエリから PII・個体識別子を取り除き、安全な車種・型式トークンのみを残すフィルタです。
nonisolated enum VehicleLookupQueryPIIFilter {
    /// 除去対象の不可視・ゼロ幅・BiDi 制御 Unicode スカラー範囲です。
    private static let invisibleScalarRanges: [ClosedRange<UInt32>] = [
        0x00AD...0x00AD,
        0x061C...0x061C,
        0x200B...0x200F,
        0x202A...0x202E,
        0x2060...0x206F,
        0xFEFF...0xFEFF,
        0xE0000...0xE007F,
    ]

    private static let piiPatterns: [NSRegularExpression] = [
        // メールアドレス
        #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#,
        // 17 桁 VIN（I/O/Q 誤記を含む・少なくとも 1 桁の数字を含む 17 桁英数字）
        #"(?i)(?<![A-Z0-9])(?=[A-Z0-9]*\d)[A-Z0-9]{17}(?![A-Z0-9])"#,
        // 日本のナンバープレート表記（地名 + 分類番号 + ひらがな + 一連番号）
        #"[\p{Han}\p{Hiragana}\p{Katakana}]{1,4}\s*(?:\d{2,3}[A-Za-z]?|\d[A-Za-z0-9]{2})\s*[ぁ-ん]\s*(?:[・･.]*\d{1,2}-\d{2}|[・･.]*\d{1,4})"#,
        // 日本の車台番号（例: ZD8-012345, E-BNR32-012345, 3BA-ZD8-012345）※ 3BA-ZD8 等の型式は保持
        #"(?i)(?<![A-Za-z0-9-])[A-Za-z0-9]{1,8}(?:-[A-Za-z0-9]{2,8})?-\d{6,8}(?![A-Za-z0-9-])"#,
        // 国際電話番号（+国番号）
        #"(?<!\d)\+\d{1,3}[-\s.]?\(?\d{1,4}\)?[-\s.]?\d{1,4}[-\s.]?\d{3,4}(?!\d)"#,
        // 国内ハイフン・空白・括弧区切り電話番号（例: 090-1234-5678, 03(1234)5678）
        #"(?<![A-Za-z0-9-])0\d{1,4}(?:\(\d{1,4}\)|[-\s]\d{1,4}[-\s])\d{3,4}(?![A-Za-z0-9-])"#,
        // 国内先頭市外局番括弧付き電話番号（例: (03)1234-5678）
        #"(?<![A-Za-z0-9-])\(0\d{1,4}\)[-\s]?\d{1,4}[-\s]?\d{3,4}(?![A-Za-z0-9-])"#,
        // 国内連続桁電話番号（10〜11 桁）
        #"(?<![A-Za-z0-9-])0\d{9,10}(?![A-Za-z0-9-])"#,
        // 北米形式電話番号
        #"(?<![A-Za-z0-9-])\(?\d{3}\)?[-\s.]\d{3}[-\s.]\d{4}(?![A-Za-z0-9-])"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    /// 検索入力から VIN・メールアドレス・電話番号・ナンバープレート・車台番号を除去します。
    ///
    /// 責務: 不可視文字・制御文字の除去と全角 ASCII 正規化を先行実施し、個体識別子を取り除いた上で `3BA-ZD8`・`DBA-ZN6`・`ZN8` 等の車種・型式トークンを保持します。
    /// - Parameter query: ユーザー入力由来の生クエリ文字列。
    /// - Returns: PII を除去し空白を正規化した検索文字列。有効トークンが残らない場合は空文字。
    static func sanitize(_ query: String) -> String {
        let stripped = stripControlAndInvisibleCharacters(from: query)
        var working = normalizeFullwidthASCIIAndHyphens(stripped)
        for regex in piiPatterns {
            let range = NSRange(working.startIndex..<working.endIndex, in: working)
            working = regex.stringByReplacingMatches(in: working, range: range, withTemplate: " ")
        }
        return working
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .map(String.init)
            .joined(separator: " ")
    }

    /// 不可視文字・ゼロ幅文字・BiDi 制御文字および ASCII 制御文字を除去します。
    ///
    /// 責務: 改行・タブのみ空白区切りとして保持し、ゼロ幅文字等による PII 分断回避を無効化します。
    private static func stripControlAndInvisibleCharacters(from text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            let value = scalar.value
            if value == 0x09 || value == 0x0A || value == 0x0D || value == 0x2028 || value == 0x2029 {
                result.append(" ")
                continue
            }
            if CharacterSet.controlCharacters.contains(scalar)
                || invisibleScalarRanges.contains(where: { $0.contains(value) }) {
                continue
            }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    /// 全角 ASCII・全角スペース・全角ハイフン類を半角 ASCII へ正規化します。
    ///
    /// 責務: カタカナ長音記号（`ー`）や漢字を損なわず、全角表記の VIN・電話番号・車台番号を検出可能にします。
    private static func normalizeFullwidthASCIIAndHyphens(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            let value = scalar.value
            if value == 0x3000 {
                result.append(" ")
            } else if value == 0x2212 || (0x2010...0x2015).contains(value) {
                result.append("-")
            } else if (0xFF01...0xFF5E).contains(value),
                      let half = Unicode.Scalar(value - 0xFEE0) {
                result.unicodeScalars.append(half)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}
