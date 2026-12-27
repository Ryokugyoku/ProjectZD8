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

    /// 事前コンパイル済み正規表現エントリです。
    private struct CompiledRegexEntry {
        let pattern: String
        let regex: NSRegularExpression
    }

    /// ルール1件の定義です。
    private struct RuleEntry {
        let category: ViolationCategory
        let phrases: [String]
        let regexEntries: [CompiledRegexEntry]

        /// 禁止語句と正規表現文字列からルール定義を初期化します。
        ///
        /// 責務: 正規表現を事前コンパイルし、検査時の都度コンパイルを排除します。
        init(category: ViolationCategory, phrases: [String], regexPatterns: [String]) {
            self.category = category
            self.phrases = phrases
            self.regexEntries = regexPatterns.compactMap { pattern in
                guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                    return nil
                }
                return CompiledRegexEntry(pattern: pattern, regex: regex)
            }
        }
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
        let range = NSRange(normalizedText.startIndex..<normalizedText.endIndex, in: normalizedText)
        for entry in rule.regexEntries where entry.regex.firstMatch(in: normalizedText, options: [], range: range) != nil {
            violations.append(Violation(category: rule.category, matchedTerm: entry.pattern))
        }
    }

    /// カテゴリ別の禁止フレーズ・正規表現ルール一覧です。
    private static let rules: [RuleEntry] = [
        RuleEntry(
            category: .healthPercentage,
            phrases: [
                "ヘルススコア", "ヘルス割合", "ヘルス率", "健康度", "健全度", "健康スコア", "残存健全度",
                "バッテリー劣化率", "電池劣化率", "劣化率", "劣化度", "損耗率", "摩耗率",
                "health score", "health percentage", "health rating", "state of health", "% health",
                "battery health", "battery degradation", "degradation rate", "wear rate"
            ],
            regexPatterns: [
                #"\d+(?:\.\d+)?\s*%\s*(?:健康|健全|ヘルス|劣化|health|degradation)"#,
                #"(?:健康|健全|ヘルス|劣化率|劣化度|健康度|健全度|health)\s*[:：]?\s*\d+(?:\.\d+)?\s*%"#,
                #"\bsoh\b"#
            ]
        ),
        RuleEntry(
            category: .remainingLife,
            phrases: [
                "残存寿命", "残り寿命", "余命", "耐用寿命", "寿命予測", "推定寿命",
                "あと何km", "あとどれだけ走れる", "残り走行可能距離", "使用限界まで",
                "remaining life", "remaining useful life", "remaining lifespan", "remaining service life",
                "lifespan remaining", "life expectancy", "time to failure", "end of life"
            ],
            regexPatterns: []
        ),
        RuleEntry(
            category: .faultDiagnosis,
            phrases: [
                "故障している", "故障しています", "故障と診断", "故障と判断", "故障と判定", "故障確定", "故障原因は", "故障の疑い",
                "不具合確定", "不具合と診断", "破損している", "破損しています",
                "異常なし", "異常はありません", "異常あり", "異常と診断", "異常確定",
                "正常と診断", "正常と判断", "問題なし", "問題ありません",
                "confirmed fault", "fault confirmed", "failure confirmed", "fault detected",
                "component failure", "confirmed defect", "defect detected", "is faulty", "is defective", "is broken", "is malfunctioning",
                "no fault", "no anomaly", "no defect", "no defects", "no issues found",
                "fault diagnosis", "vehicle is healthy", "system is healthy"
            ],
            regexPatterns: []
        ),
        RuleEntry(
            category: .repairPrescription,
            phrases: [
                "交換が必要", "交換してください", "交換すべき", "交換必須", "交換推奨", "交換を推奨",
                "部品交換が必要", "部品の交換が必要", "部品交換を推奨", "交換時期です", "交換時期に達しました",
                "修理が必要", "修理してください", "修理すべき", "修理必須", "修理推奨", "修理を推奨",
                "整備を推奨", "整備が必要", "整備必須",
                "must be replaced", "needs replacement", "should be replaced",
                "replacement needed", "replacement required", "exchange needed", "exchange required",
                "repair required", "repair needed", "needs repair", "must be repaired", "should be repaired",
                "prescribe repair", "recommend replacement", "recommend repair"
            ],
            regexPatterns: []
        ),
        RuleEntry(
            category: .healthyBaselineClaim,
            phrases: [
                "健全なベースライン", "健全ベースライン", "正常なベースライン", "正常ベースライン",
                "健康な基準", "正常な基準", "健全な基準", "正常基準値", "健全基準",
                "healthy baseline", "confirmed healthy", "verified healthy", "normal baseline",
                "healthy reference", "normal reference baseline"
            ],
            regexPatterns: []
        )
    ]
}
