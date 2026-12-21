import Foundation

/// 車両変化検知要件に基づき、ヘルス割合・残存寿命・故障断定・修理処方・健全ベースライン等の禁止表現を検出するバリデータです。
nonisolated public struct SessionAnalysisSafetyValidator: Sendable {
    /// 検出された禁止表現のカテゴリです。
    nonisolated public enum ViolationCategory: String, CaseIterable, Codable, Equatable, Sendable {
        /// ヘルススコアや健康度（%）を表す表現です。
        case healthPercentage
        /// 残存寿命や残り走行可能距離を断定する表現です。
        case remainingLife
        /// 故障・破損・異常の有無を診断・断定する表現です。
        case faultDiagnosis
        /// 部品交換や修理手順を処方する表現です。
        case repairPrescription
        /// 「健全なベースライン」「正常な基準」を断定する表現です。
        case healthyBaselineClaim
    }

    /// 検出された個別の違反情報です。
    nonisolated public struct Violation: Equatable, Sendable {
        /// 違反カテゴリです。
        public let category: ViolationCategory
        /// 一致した表現またはパターンです。
        public let matchedTerm: String

        /// 各項目を指定して `Violation` を生成します。
        ///
        /// 責務: 全保持項目を指定値で初期化します。
        public init(
            category: ViolationCategory,
            matchedTerm: String
        ) {
            self.category = category
            self.matchedTerm = matchedTerm
        }
    }

    /// 検証結果です。
    nonisolated public enum ValidationResult: Equatable, Sendable {
        /// 禁止表現は検出されませんでした。
        case valid
        /// 1件以上の禁止表現が検出されました。
        case rejected([Violation])

        /// 検証を通過したかを示します。
        public var isValid: Bool {
            if case .valid = self { return true }
            return false
        }
    }

    /// ルール1件の定義です。
    private struct RuleEntry {
        let category: ViolationCategory
        let phrases: [String]
        let regexPatterns: [String]
    }

    /// バリデータを初期化します。
    ///
    /// 責務: 禁止表現検査ポリシーを生成します。
    public init() {}

    /// 単一テキストに禁止表現が含まれないかを検査します。
    ///
    /// 責務: 日英の禁止語句および数値割合パターンを検査し、違反があれば理由付きで拒否します。
    /// - Parameter text: 検査対象の文字列。
    /// - Returns: 検査結果（`.valid` または `.rejected`）。
    public func validate(_ text: String) -> ValidationResult {
        let normalized = normalizeText(text)
        guard !normalized.isEmpty else {
            return .valid
        }
        var violations: [Violation] = []
        for rule in Self.rules {
            collectPhraseViolations(in: normalized, rule: rule, into: &violations)
            collectRegexViolations(in: normalized, rule: rule, into: &violations)
        }
        return violations.isEmpty ? .valid : .rejected(violations)
    }

    /// 複数テキストを一括で検査します。
    ///
    /// 責務: 見出し・要約・箇条書き等の複数文字列をまとめて検査し、すべての違反を集約します。
    /// - Parameter texts: 検査対象の文字列配列。
    /// - Returns: すべて通過すれば `.valid`、1件でも違反があれば `.rejected`。
    public func validateAll(_ texts: [String]) -> ValidationResult {
        var allViolations: [Violation] = []
        for text in texts {
            if case let .rejected(violations) = validate(text) {
                allViolations.append(contentsOf: violations)
            }
        }
        return allViolations.isEmpty ? .valid : .rejected(allViolations)
    }

    /// 単一テキストが安全要件を満たすかを真偽値で返します。
    ///
    /// 責務: `validate(_:)` の結果から許可可否のみを簡潔に判定します。
    /// - Parameter text: 検査対象の文字列。
    /// - Returns: 禁止表現がなければ `true`。
    public func isSafe(_ text: String) -> Bool {
        validate(text).isValid
    }

    /// 全角半角・大文字小文字・連続空白を検査用に正規化します。
    ///
    /// 責務: 半角カタカナを全角化し、全角英数記号・空白のみ半角化して表記揺れのすり抜けを防ぎます。
    private func normalizeText(_ text: String) -> String {
        let fullwidth = text.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? text
        let normalizedScalars = fullwidth.unicodeScalars.map(normalizeScalar)
        return String(String.UnicodeScalarView(normalizedScalars))
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// 全角英数記号と全角スペースを半角へ統一します。
    ///
    /// 責務: カタカナの全角性を保持したまま ASCII 領域のみを半角化します。
    private func normalizeScalar(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        if scalar.value == 0x3000 { return Unicode.Scalar(0x20) }
        if (0xFF01...0xFF5E).contains(scalar.value),
           let halfwidth = Unicode.Scalar(scalar.value - 0xFEE0) {
            return halfwidth
        }
        return scalar
    }

    /// 固定語句リストとの一致を収集します。
    ///
    /// 責務: カテゴリの禁止フレーズが正規化済みテキストに含まれるか確認します。
    private func collectPhraseViolations(
        in normalizedText: String,
        rule: RuleEntry,
        into violations: inout [Violation]
    ) {
        for phrase in rule.phrases where normalizedText.contains(phrase) {
            violations.append(Violation(category: rule.category, matchedTerm: phrase))
        }
    }

    /// 正規表現パターンとの一致を収集します。
    ///
    /// 責務: 数値と%を含む健康度スコア等の動的禁止表現を検出します。
    private func collectRegexViolations(
        in normalizedText: String,
        rule: RuleEntry,
        into violations: inout [Violation]
    ) {
        for pattern in rule.regexPatterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }
            let range = NSRange(normalizedText.startIndex..<normalizedText.endIndex, in: normalizedText)
            if regex.firstMatch(in: normalizedText, options: [], range: range) != nil {
                violations.append(Violation(category: rule.category, matchedTerm: pattern))
            }
        }
    }

    /// カテゴリ別の禁止フレーズ・正規表現ルール一覧です。
    private static let rules: [RuleEntry] = [
        RuleEntry(
            category: .healthPercentage,
            phrases: [
                "ヘルススコア", "ヘルス割合", "ヘルス率", "健康度", "健全度", "健康スコア", "残存健全度",
                "health score", "health percentage", "health rating", "state of health", "% health"
            ],
            regexPatterns: [
                #"\d+\s*%\s*(?:健康|健全|ヘルス|health)"#,
                #"(?:健康|健全|ヘルス|health)\s*[:：]?\s*\d+\s*%"#
            ]
        ),
        RuleEntry(
            category: .remainingLife,
            phrases: [
                "残存寿命", "残り寿命", "余命", "耐用寿命", "あと何km", "あとどれだけ走れる",
                "remaining life", "remaining useful life", "lifespan remaining", "life expectancy"
            ],
            regexPatterns: []
        ),
        RuleEntry(
            category: .faultDiagnosis,
            phrases: [
                "故障している", "故障しています", "故障と診断", "故障確定", "故障原因は",
                "破損している", "破損しています", "異常なし", "異常はありません", "異常あり", "異常と診断",
                "confirmed fault", "component failure", "is faulty", "is defective", "is broken",
                "no fault", "no anomaly", "fault diagnosis", "vehicle is healthy"
            ],
            regexPatterns: []
        ),
        RuleEntry(
            category: .repairPrescription,
            phrases: [
                "交換が必要", "交換してください", "交換すべき", "修理が必要", "修理してください",
                "修理すべき", "整備を推奨", "部品交換を推奨",
                "must be replaced", "needs replacement", "should be replaced", "repair required", "prescribe repair"
            ],
            regexPatterns: []
        ),
        RuleEntry(
            category: .healthyBaselineClaim,
            phrases: [
                "健全なベースライン", "正常なベースライン", "正常ベースライン", "健康な基準",
                "healthy baseline", "confirmed healthy", "normal baseline"
            ],
            regexPatterns: []
        )
    ]
}
