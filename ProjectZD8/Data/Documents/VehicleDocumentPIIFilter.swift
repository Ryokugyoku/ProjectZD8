import Foundation

/// 車検証・登録証・Web テキストから個人識別情報（PII）を保守的に除去・マスクするフィルタです。
nonisolated struct VehicleDocumentPIIFilter: Sendable {
    /// 正規表現と置換文字列の組を表すルール定義です。
    private struct ReplacementRule: Sendable {
        let regex: NSRegularExpression
        let template: String
    }

    /// 改行分離された PII ラベルの後続行追跡状態です。
    private struct PendingBlock {
        var remaining: Int
        var hasConsumedLine: Bool
    }

    /// 除去対象の不可視 Unicode スカラー範囲です。
    private static let invisibleScalarRanges: [ClosedRange<UInt32>] = [
        0x00AD...0x00AD,
        0x061C...0x061C,
        0x200B...0x200F,
        0x202A...0x202E,
        0x2060...0x206F,
        0xFEFF...0xFEFF,
        0xE0000...0xE007F,
    ]

    /// 行単位で個人情報ラベル以降をマスクするための正規表現一覧です。
    private static let labeledLineRules: [ReplacementRule] = buildRules([
        (
            #"(?im)^((?:所有者の氏名又は名称|所有者の氏名|使用者の氏名又は名称|使用者の氏名|氏名又は名称|"#
                + #"氏名|所有者|使用者|所有者の住所|使用者の住所|使用の本拠の位置|本拠の位置|住所|"#
                + #"自動車登録番号又は車両番号|自動車登録番号|車両番号|登録番号|電話番号|連絡先|メールアドレス)"#
                + #"\s*[:：]?\s*)(.+)$"#,
            "$1[REDACTED_PII]"
        ),
        (
            #"(?im)^((?:Registered\s+Owner(?:'s\s+Name)?|Owner(?:'s)?\s+Name|Owner|Registered\s+Keeper|"#
                + #"Keeper|Holder(?:'s)?\s+Name|Holder|(?:Mailing\s+|Residential\s+|Street\s+)?Address|"#
                + #"License\s+Plate(?:\s+No\.?|\s+Number)?|Plate(?:\s+No\.?|\s+Number)?|"#
                + #"Registration\s+(?:No\.?|Number)|Reg\.?\s*No\.?|Tag\s+No\.?|VRM|"#
                + #"Phone(?:\s+No\.?|\s+Number)?|Tel(?:ephone)?|Mobile|E-?mail(?:\s+Address)?)"#
                + #"\s*[:：]\s*|^(?:Full\s+|Owner'?s?\s+|User'?s?\s+|Driver'?s?\s+|Holder'?s?\s+)?Name"#
                + #"\s*[:：]\s*)(.+)$"#,
            "$1[REDACTED_PII]"
        ),
    ])

    /// 値を持たない住所系 PII ラベル単独行（複数行住所の開始見出し）の判定正規表現です。
    private static let standaloneAddressLabelRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(?:所有者の住所|使用者の住所|使用の本拠の位置|本拠の位置|住所|"#
            + #"(?:Mailing\s+|Residential\s+|Street\s+)?Address)\s*[:：]?\s*$"#,
        options: [.caseInsensitive]
    )

    /// 値を持たない一般 PII ラベル単独行の判定正規表現です。
    private static let standalonePIILabelRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(?:所有者の氏名又は名称|所有者の氏名|使用者の氏名又は名称|使用者の氏名|氏名又は名称|"#
            + #"氏名|所有者|使用者|自動車登録番号又は車両番号|自動車登録番号|車両番号|登録番号|"#
            + #"電話番号|連絡先|メールアドレス|Registered\s+Owner(?:'s\s+Name)?|Owner(?:'s)?\s+Name|"#
            + #"Owner|Registered\s+Keeper|Keeper|Holder(?:'s)?\s+Name|Holder|"#
            + #"License\s+Plate(?:\s+No\.?|\s+Number)?|Plate(?:\s+No\.?|\s+Number)?|"#
            + #"Registration\s+(?:No\.?|Number)|Reg\.?\s*No\.?|Tag\s+No\.?|VRM|"#
            + #"Phone(?:\s+No\.?|\s+Number)?|Tel(?:ephone)?|Mobile|E-?mail(?:\s+Address)?|"#
            + #"(?:Full\s+|Owner'?s?\s+|User'?s?\s+|Driver'?s?\s+|Holder'?s?\s+)?Name)\s*[:：]?\s*$"#,
        options: [.caseInsensitive]
    )

    /// 車両スペックの既知ラベル行（次行置換から保護すべき見出し）の判定正規表現です。
    private static let vehicleSpecLabelRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(?:車名|車両名|型式|車両型式|原動機の型式|エンジン型式|総排気量|排気量|燃料の種類|"#
            + #"燃料|タンク容量|初度登録|初度登録年月|年式|モデル年|車台番号|"#
            + #"Vehicle\s*Name|Make|Manufacturer|Model(?:\s*Name|\s*Code|\s*Year)?|"#
            + #"Engine(?:\s*Code|\s*Type|\s*Model)?|Fuel(?:\s*Type|\s*Tank\s*Capacity)?|Powertrain|Year)\b"#,
        options: [.caseInsensitive]
    )

    /// テキスト全体へ適用する順序付き PII 置換ルール一覧です。
    private static let patternRules: [ReplacementRule] = buildRules([
        (#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#, "[REDACTED_EMAIL]"),
        (#"(?<!\d)0\d{1,4}[-‐‑–—−ー(]\d{1,4}[-‐‑–—−ー)]\d{3,4}(?!\d)"#, "[REDACTED_PHONE]"),
        (#"(?<!\d)0[789]0\d{8}(?!\d)"#, "[REDACTED_PHONE]"),
        (
            #"(?<!\w)\+\d{1,3}[-.\s]?\(?\d{1,4}\)?[-.\s]?\d{1,4}[-.\s]?\d{3,4}(?:[-.\s]?\d{1,4})?(?!\d)"#,
            "[REDACTED_PHONE]"
        ),
        (#"(?<!\d)\(?\d{3}\)?[-.\s]\d{3}[-.\s]\d{4}(?!\d)"#, "[REDACTED_PHONE]"),
        (#"〒\s*\d{3}[-‐‑–—−ー]\d{4}"#, "[REDACTED_POSTAL]"),
        (#"(?<!\d)\d{3}[-‐‑–—−ー]\d{4}(?!\d)"#, "[REDACTED_POSTAL]"),
        (#"(?<![A-Z0-9])\d{5}-\d{4}(?!\d)"#, "[REDACTED_POSTAL]"),
        (#"\b[A-Z]{2}\s+\d{5}\b"#, "[REDACTED_POSTAL]"),
        (#"(?<![A-Z0-9])[A-Z]{1,2}\d[A-Z\d]?\s+\d[A-Z]{2}(?![A-Z0-9])"#, "[REDACTED_POSTAL]"),
        (#"(?i)(?<![A-Z0-9])(?=[A-HJ-NPR-Z0-9]*\d)[A-HJ-NPR-Z0-9]{17}(?![A-Z0-9])"#, "[REDACTED_VIN]"),
        (
            #"[\p{Han}\u3041-\u3096]{1,4}\s*(?:\d{2,3}[A-Z]?|\d[A-Z0-9]{2})\s*[\u3041-\u3096A-Z]"#
                + #"\s*(?:\d{1,2}[-‐‑–—−ー・]\d{2}|・{1,3}\d{1,3}|\d{1,4})(?!\d)"#,
            "[REDACTED_PLATE]"
        ),
        (#"(?<![A-Z0-9])[A-Z]{2}\d{2}\s?[A-Z]{3}(?![A-Z0-9])"#, "[REDACTED_PLATE]"),
        (#"(?<![A-Z0-9])[A-Z]{2}-\d{3}-[A-Z]{2}(?![A-Z0-9])"#, "[REDACTED_PLATE]"),
        (#"(?<![A-Z0-9])[A-ZÄÖÜ]{1,3}-[A-Z]{1,2}\s+\d{1,4}[EH]?(?![A-Z0-9])"#, "[REDACTED_PLATE]"),
        (
            #"(?i)((?:車台番号|Chassis\s*(?:No\.?|Number)|Frame\s*(?:No\.?|Number))\s*[:：]?\s*\n?\s*"#
                + #"[A-Z0-9]{2,8}(?:\s*[-‐‑–—−ー]\s*[A-Z0-9]{2,8})?)\s*[-‐‑–—−ー\s]\s*\d{4,9}\b"#,
            "$1-[REDACTED_SERIAL]"
        ),
        (
            #"(?i)((?:車台番号|Chassis\s*(?:No\.?|Number)|Frame\s*(?:No\.?|Number))\s*[:：]?\s*\n?\s*)"#
                + #"([A-Z0-9]{2,4}-)?([A-Z]{1,4}\d?[A-Z]{0,2})(\d{5,9})\b"#,
            "$1$2$3-[REDACTED_SERIAL]"
        ),
        (
            #"(?i)((?:車台番号|Chassis\s*(?:No\.?|Number)|Frame\s*(?:No\.?|Number))\s*[:：]?\s*\n?\s*)\d{4,12}\b"#,
            "$1[REDACTED_SERIAL]"
        ),
        (
            #"(?i)(?<![A-Z0-9])([A-Z0-9]{2,8}(?:-[A-Z0-9]{2,8})?)\s*[-‐‑–—−ー]\s*(\d{5,8})(?![A-Z0-9-])"#,
            "$1-[REDACTED_SERIAL]"
        ),
    ])

    /// フィルタを生成します。
    ///
    /// 責務: 既定の保守的 PII マスク規則を備えたフィルタを初期化します。
    init() {}

    /// 複数行テキストから個人識別情報を除去・マスクした結果を返します。
    ///
    /// 責務: 不可視文字除去と全角 ASCII 正規化を先行実施し、PII ラベル行（複数行住所含む）・VIN・車台シリアル部・各種番号を除去します。
    /// - Parameter rawText: OCR や Web ページから取得した生テキスト。
    /// - Returns: PII をマスク済みの非 PII テキスト。
    func sanitize(_ rawText: String) -> String {
        let stripped = Self.stripControlAndInvisibleCharacters(from: rawText)
        let normalized = Self.normalizeFullwidthASCII(stripped)
        let lines = normalized.components(separatedBy: .newlines)
        let redactedLines = redactLabeledLines(lines)
        return applyRules(Self.patternRules, to: redactedLines.joined(separator: "\n"))
    }

    /// LLM 出力などの単一フィールド値へ PII フィルタと制御文字除去を再適用します。
    ///
    /// 責務: 抽出された単一項目から改行・制御文字・不可視文字および万が一残存した PII を除去します。
    /// - Parameter rawField: サニタイズ対象の単一文字列。
    /// - Returns: 制御文字・PII を除去して前後空白を整えた文字列。
    func sanitizeField(_ rawField: String) -> String {
        let sanitized = sanitize(rawField)
        return sanitized
            .replacingOccurrences(of: #"[\r\n\t]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 改行正規化（`\r` → `\n`）と不要制御文字・不可視 Unicode 文字の除去を行います。
    ///
    /// 責務: ゼロ幅文字・BiDi 制御・Soft Hyphen・Unicode Tags 等を用いた PII 検出回避とインジェクションを無効化します。
    static func stripControlAndInvisibleCharacters(from text: String) -> String {
        let normalizedNewlines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{2028}", with: "\n")
            .replacingOccurrences(of: "\u{2029}", with: "\n")
        var result = ""
        result.reserveCapacity(normalizedNewlines.count)
        for scalar in normalizedNewlines.unicodeScalars {
            let v = scalar.value
            if v == 0x0A || v == 0x09 {
                result.unicodeScalars.append(scalar)
                continue
            }
            if CharacterSet.controlCharacters.contains(scalar)
                || invisibleScalarRanges.contains(where: { $0.contains(v) }) {
                continue
            }
            result.unicodeScalars.append(scalar)
        }
        return result
    }

    /// 全角 ASCII（英数字・記号・`U+FF0D`）および全角スペースのみを半角へ正規化します。
    ///
    /// 責務: 全角カタカナ・長音記号・漢字を保持しつつ、全角表記の VIN・車台番号・電話番号・郵便番号を確実に検出可能にします。
    static func normalizeFullwidthASCII(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v == 0x3000 {
                result.append(" ")
            } else if (0xFF01...0xFF5E).contains(v),
                      let half = Unicode.Scalar(v - 0xFEE0) {
                result.unicodeScalars.append(half)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// 行単位での PII ラベル同一行および改行分離後続行（複数行住所含む）をマスクします。
    ///
    /// 責務: 単独 PII ラベルや住所見出しの直後に続く個人情報行を、既知ラベル行の出現まで安全に置換します。
    private func redactLabeledLines(_ lines: [String]) -> [String] {
        var output: [String] = []
        output.reserveCapacity(lines.count)
        var pending: PendingBlock?

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let nextLine = consumePendingLineIfApplicable(trimmed, pending: &pending) {
                output.append(nextLine ?? line)
                continue
            }
            if matches(Self.standaloneAddressLabelRegex, in: trimmed) {
                pending = PendingBlock(remaining: 4, hasConsumedLine: false)
                output.append(line)
            } else if matches(Self.standalonePIILabelRegex, in: trimmed) {
                pending = PendingBlock(remaining: 1, hasConsumedLine: false)
                output.append(line)
            } else {
                output.append(applyRules(Self.labeledLineRules, to: line))
            }
        }
        return output
    }

    /// 追跡中の単独ラベル状態に応じて現在行を処理し、処理済みなら置換後行（または元行維持の `nil`）、継続外なら関数自体が `nil` を返します。
    ///
    /// 責務: 空行・別ラベルでの状態解除と、一般 1 行または複数行住所マスクの状態遷移を単一箇所で制御します。
    private func consumePendingLineIfApplicable(
        _ trimmed: String,
        pending: inout PendingBlock?
    ) -> String?? {
        guard var block = pending else {
            return nil
        }
        if isBoundaryLabelLine(trimmed) {
            pending = nil
            return nil
        }
        if trimmed.isEmpty {
            if block.hasConsumedLine { pending = nil }
            return .some(nil)
        }
        block.remaining -= 1
        block.hasConsumedLine = true
        pending = block.remaining > 0 ? block : nil
        return .some("[REDACTED_PII]")
    }

    /// 行が既存のラベル見出し（PII ラベルまたは車両スペックラベル）かを判定します。
    ///
    /// 責務: 後続行マスクを打ち切るべき境界見出しを識別します。
    private func isBoundaryLabelLine(_ trimmed: String) -> Bool {
        matches(Self.standaloneAddressLabelRegex, in: trimmed)
            || matches(Self.standalonePIILabelRegex, in: trimmed)
            || matches(Self.vehicleSpecLabelRegex, in: trimmed)
            || Self.labeledLineRules.contains { matches($0.regex, in: trimmed) }
    }

    /// 文字列全体が指定の正規表現に一致するかを判定します。
    ///
    /// 責務: ラベル判定用正規表現の一致確認を安全に実行します。
    private func matches(_ regex: NSRegularExpression?, in text: String) -> Bool {
        guard let regex, !text.isEmpty else {
            return false
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }

    /// 正規表現ルール配列を順番に適用します。
    ///
    /// 責務: 指定テキスト全体に対してルールリストを直列適用します。
    private func applyRules(_ rules: [ReplacementRule], to input: String) -> String {
        var current = input
        for rule in rules {
            let range = NSRange(current.startIndex..<current.endIndex, in: current)
            current = rule.regex.stringByReplacingMatches(
                in: current,
                options: [],
                range: range,
                withTemplate: rule.template
            )
        }
        return current
    }

    /// パターン文字列群から正規表現ルール一覧をコンパイルします。
    ///
    /// 責務: 静的正規表現テーブルを初期化時に安全に構築します。
    private static func buildRules(_ definitions: [(String, String)]) -> [ReplacementRule] {
        definitions.compactMap { pattern, template in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
                return nil
            }
            return ReplacementRule(regex: regex, template: template)
        }
    }
}
