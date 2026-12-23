import Foundation

/// RFC 9309 準拠の `robots.txt` ルールセットを解析・評価する純粋な構造体です。
nonisolated struct RobotsTxtRuleSet: Sendable, Equatable {
    /// 1 件の `Allow` / `Disallow` ルール。
    nonisolated struct Rule: Sendable, Equatable {
        /// 許可ルールなら `true`、不許可ルールなら `false`。
        let isAllow: Bool
        /// パーセントエンコード正規化済みのパスパターン。
        let pattern: String
        /// ルール評価に用いるパターン長（UTF-8 バイト数）。
        let matchLength: Int
    }

    /// 1 つ以上の `User-agent` に紐づくルール群。
    private nonisolated struct Group: Sendable, Equatable {
        let agents: [String]
        let rules: [Rule]
    }

    private let groups: [Group]

    /// `robots.txt` 本文を解析してルールセットを構築します。
    ///
    /// 責務: BOM 除去・コメント除去・連続 `User-agent` 統合・大文字小文字非区別ディレクティブ・パーセントエンコード正規化を行います。
    /// - Parameter content: `robots.txt` のテキスト内容。
    init(content: String) {
        self.groups = Self.parseGroups(from: content)
    }

    /// 指定 URL が対象 User-Agent に対してクロール許可されているかを判定します。
    ///
    /// 責務: 指定 UA 優先／`*` フォールバックでグループを解決し、最長一致（同長は `Allow` 優先）で許可可否を返します。
    /// - Parameters:
    ///   - url: 判定対象の URL。
    ///   - userAgent: 自身の製品トークン（例: `"RevTorqueInsight"`）。
    /// - Returns: 取得が許可されていれば `true`、禁止されていれば `false`。
    func isAllowed(url: URL, userAgent: String) -> Bool {
        let activeRules = resolvedRules(for: userAgent)
        guard !activeRules.isEmpty else {
            return true
        }
        let targetPath = Self.normalizedTargetPath(from: url)
        var bestRule: Rule?
        for rule in activeRules where Self.matches(pattern: rule.pattern, target: targetPath) {
            if Self.isHigherPriority(candidate: rule, current: bestRule) {
                bestRule = rule
            }
        }
        return bestRule?.isAllow ?? true
    }

    /// 指定 User-Agent に適用されるルール一覧を解決します。
    ///
    /// 責務: 明示 UA に一致するグループがあればすべて結合して優先し、無ければ `*` グループを返します。
    func resolvedRules(for userAgent: String) -> [Rule] {
        let token = Self.extractProductToken(userAgent)
        if !token.isEmpty {
            let specific = groups.filter { group in
                group.agents.contains { Self.extractProductToken($0) == token }
            }
            if !specific.isEmpty {
                return specific.flatMap(\.rules)
            }
        }
        return groups
            .filter { $0.agents.contains("*") }
            .flatMap(\.rules)
    }

    /// 候補ルールが現在の最良一致ルールより優先されるかを判定します。
    ///
    /// 責務: 長いパターンを優先し、同長の場合は `Allow` を優先します（RFC 9309 §2.2.2）。
    private static func isHigherPriority(candidate: Rule, current: Rule?) -> Bool {
        guard let current else { return true }
        if candidate.matchLength != current.matchLength {
            return candidate.matchLength > current.matchLength
        }
        return candidate.isAllow && !current.isAllow
    }

    /// グループ解析中の蓄積状態。
    private struct ParseState {
        var groups: [Group] = []
        var currentAgents: [String] = []
        var currentRules: [Rule] = []
        var hasSeenGroupRule = false

        /// 蓄積中の `User-agent` とルール群を確定グループへ追加し、状態を初期化します。
        ///
        /// 責務: 空でない `currentAgents` を1つの `Group` として確定し、次グループの解析へ備えます。
        mutating func flushCurrentGroup() {
            guard !currentAgents.isEmpty else { return }
            groups.append(Group(agents: currentAgents, rules: currentRules))
            currentAgents = []
            currentRules = []
            hasSeenGroupRule = false
        }
    }

    /// `robots.txt` 本文からグループ列を解析します。
    ///
    /// 責務: 連続する `User-agent:` 行を単一グループへまとめ、後続のルール行と関連付けます。
    private static func parseGroups(from content: String) -> [Group] {
        var state = ParseState()
        for rawLine in splitNormalizedLines(content) {
            guard let entry = parseDirectiveLine(rawLine) else { continue }
            applyDirective(entry, to: &state)
        }
        state.flushCurrentGroup()
        return state.groups
    }

    /// 単一のディレクティブ行を解析状態へ反映します。
    ///
    /// 責務: `user-agent`・`allow`・`disallow`・その他グループ内ディレクティブの境界を処理します。
    private static func applyDirective(_ entry: (directive: String, value: String), to state: inout ParseState) {
        if entry.directive == "user-agent" {
            if state.hasSeenGroupRule {
                state.flushCurrentGroup()
            }
            if !entry.value.isEmpty {
                state.currentAgents.append(entry.value.lowercased())
            }
            return
        }
        guard !state.currentAgents.isEmpty else { return }
        if entry.directive == "allow" || entry.directive == "disallow" {
            state.hasSeenGroupRule = true
            guard !entry.value.isEmpty else { return }
            let normalized = normalizePercentEncoding(entry.value)
            state.currentRules.append(
                Rule(isAllow: entry.directive == "allow", pattern: normalized, matchLength: normalized.utf8.count)
            )
        } else if entry.directive != "sitemap" {
            state.hasSeenGroupRule = true
        }
    }

    /// BOM を除き、改行コードを `\n` に統一して行配列へ分割します。
    ///
    /// 責務: `\r\n` / `\r` / `\n` および UTF-8 BOM を正規化します。
    private static func splitNormalizedLines(_ content: String) -> [String] {
        var text = content
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }
        return text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
    }

    /// 1 行からコメント除去・前後空白トリム・ディレクティブ分割を行います。
    ///
    /// 責務: `#` 以降を切り落とし、`directive: value` 形式の有効行のみを小文字ディレクティブで返します。
    private static func parseDirectiveLine(_ line: String) -> (directive: String, value: String)? {
        let withoutComment: Substring
        if let hashIndex = line.firstIndex(of: "#") {
            withoutComment = line[..<hashIndex]
        } else {
            withoutComment = Substring(line)
        }
        let trimmed = withoutComment.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let colonIndex = trimmed.firstIndex(of: ":") else {
            return nil
        }
        let directive = trimmed[..<colonIndex]
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
        let value = trimmed[trimmed.index(after: colonIndex)...]
            .trimmingCharacters(in: .whitespaces)
        guard !directive.isEmpty else { return nil }
        return (directive, value)
    }

    /// User-Agent 文字列から製品トークン（`/` の前、小文字）を取り出します。
    ///
    /// 責務: `"RevTorqueInsight/1.0"` や `"RevTorqueInsight"` を `"revtorqueinsight"` へ正規化します。
    private static func extractProductToken(_ userAgent: String) -> String {
        let trimmed = userAgent.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let slash = trimmed.firstIndex(of: "/") else {
            return trimmed
        }
        return String(trimmed[..<slash])
    }

    /// 判定対象 URL からパーセントエンコード正規化済みのパス（+ クエリ）を抽出します。
    ///
    /// 責務: 空パスを `"/"` とし、クエリを含めてルール照合対象文字列を作ります。
    private static func normalizedTargetPath(from url: URL) -> String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        var raw = components?.percentEncodedPath ?? ""
        if raw.isEmpty {
            raw = "/"
        }
        if let query = components?.percentEncodedQuery {
            raw += "?\(query)"
        }
        return normalizePercentEncoding(raw)
    }

    /// RFC 9309 に従い未予約文字のデコードと予約・非 ASCII 文字の大文字 `%XX` 正規化を行います。
    ///
    /// 責務: パスとパターンを同一表記へ揃え、`%2f` と `%2F` の揺れや未予約 `%7E` の差異を解消します。
    static func normalizePercentEncoding(_ input: String) -> String {
        let bytes = Array(input.utf8)
        var output = ""
        output.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let current = bytes[index]
            if current == UInt8(ascii: "%"), index + 2 < bytes.count,
               let decoded = parseHexByte(bytes[index + 1], bytes[index + 2]) {
                output.append(formatNormalizedByte(decoded))
                index += 3
            } else if current < 0x80 {
                output.append(Character(UnicodeScalar(current)))
                index += 1
            } else {
                output.append(formatHexEscape(current))
                index += 1
            }
        }
        return output
    }

    /// 2 文字の ASCII 16 進数からバイト値を解釈します。
    ///
    /// 責務: `%XX` の 16 進数 2 桁を `UInt8` に変換します。
    private static func parseHexByte(_ high: UInt8, _ low: UInt8) -> UInt8? {
        guard let hi = hexValue(high), let lo = hexValue(low) else {
            return nil
        }
        return (hi << 4) | lo
    }

    /// 1 文字の ASCII 16 進数を 0...15 の数値へ変換します。
    ///
    /// 責務: `0-9` / `a-f` / `A-F` を数値化します。
    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"):
            return byte - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"):
            return byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"):
            return byte - UInt8(ascii: "A") + 10
        default:
            return nil
        }
    }

    /// デコード済みバイトが未予約文字なら文字へ、それ以外は `%XX` 大文字表記へ整形します。
    ///
    /// 責務: RFC 3986 未予約文字（`ALPHA` / `DIGIT` / `-` / `.` / `_` / `~`）のみデコードします。
    private static func formatNormalizedByte(_ byte: UInt8) -> String {
        if isUnreservedByte(byte) {
            return String(UnicodeScalar(byte))
        }
        return formatHexEscape(byte)
    }

    /// RFC 3986 の未予約 ASCII 文字かを判定します。
    ///
    /// 責務: `A-Z`, `a-z`, `0-9`, `-`, `.`, `_`, `~` の判定を行います。
    private static func isUnreservedByte(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
            return true
        default:
            return false
        }
    }

    /// 1 バイトを大文字 `%XX` 形式へ整形します。
    ///
    /// 責務: 予約バイト・非 ASCII バイトを `%XX` 文字列へ変換します。
    private static func formatHexEscape(_ byte: UInt8) -> String {
        let hex = String(byte, radix: 16, uppercase: true)
        return hex.count == 1 ? "%0\(hex)" : "%\(hex)"
    }

    /// パターン（`*` ワイルドカード・末尾 `$` アンカー対応）が対象パスに一致するかを判定します。
    ///
    /// 責務: 末尾 `$` 有無に応じて完全一致または前方一致としてワイルドカード照合を行います。
    private static func matches(pattern: String, target: String) -> Bool {
        var patternBytes: [UInt8]
        if pattern.hasSuffix("$") {
            patternBytes = Array(pattern.dropLast().utf8)
        } else {
            patternBytes = Array(pattern.utf8)
            patternBytes.append(UInt8(ascii: "*"))
        }
        return matchWildcard(pattern: patternBytes, target: Array(target.utf8))
    }

    /// 二重ポインタ法で `*` ワイルドカード照合を行います（ReDoS 回避）。
    ///
    /// 責務: 正規表現バックトラッキング爆発を起こさずに `*` パターンを照合します。
    private static func matchWildcard(pattern: [UInt8], target: [UInt8]) -> Bool {
        var pIndex = 0
        var tIndex = 0
        var starPatternIndex: Int?
        var starTargetIndex = 0

        while tIndex < target.count {
            if pIndex < pattern.count, pattern[pIndex] == UInt8(ascii: "*") {
                starPatternIndex = pIndex
                starTargetIndex = tIndex
                pIndex += 1
            } else if pIndex < pattern.count, pattern[pIndex] == target[tIndex] {
                pIndex += 1
                tIndex += 1
            } else if let starP = starPatternIndex {
                pIndex = starP + 1
                starTargetIndex += 1
                tIndex = starTargetIndex
            } else {
                return false
            }
        }
        while pIndex < pattern.count, pattern[pIndex] == UInt8(ascii: "*") {
            pIndex += 1
        }
        return pIndex == pattern.count
    }
}
