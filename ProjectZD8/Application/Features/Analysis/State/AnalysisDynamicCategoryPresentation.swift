import Foundation
import ZD8Domain

/// 5 系統解析画面（#13〜#17）の Tier 2 汎用動的指標セクション用純粋プレゼンテーションモデルです。
///
/// 検証済み（`.verified`）かつ公式／コミュニティ昇格済みの追加観測指標のみをカード表示用モデルへ変換し、
/// 0 件時は `isVisible == false` として空セクションを表示しません。
nonisolated struct AnalysisDynamicCategoryPresentation: Equatable, Sendable {
    /// Tier 2 動的指標カード 1 件分の純粋表示モデルです。
    nonisolated struct MetricTile: Equatable, Identifiable, Sendable {
        /// 一意識別子です（原則として整形済み OBD 要求コード）。
        let id: String
        /// 等幅表示用の 16 進 OBD 要求コード文字列です。
        let hexCode: String
        /// 指標名称またはローカライズキーです。
        let displayNameKey: String
        /// 数値の単位文字列です。
        let unit: String
        /// 有効サンプル件数です。
        let sampleCount: Int
        /// `"n = 123"` 形式の実測サンプル数文字列です。
        let sampleCountText: String
        /// 有効サンプル最小値の整形文字列です（非有限時は `"--"`）。
        let minText: String
        /// 有効サンプル中央値（p50）の整形文字列です（非有限時は `"--"`）。
        let medianText: String
        /// 有効サンプル 95 パーセンタイル値の整形文字列です（非有限時は `"--"`）。
        let p95Text: String
        /// 有効サンプル最大値の整形文字列です（非有限時は `"--"`）。
        let maxText: String
        /// 最新観測値の整形文字列です（未観測・非有限時は `"--"`）。
        let latestText: String
        /// 実測中央サンプリング間隔の整形文字列です（算出不能時は `"--"`）。
        let medianGapText: String
        /// PID 定義の由来（公式／コミュニティ承認済み）を示すローカライズキーです。
        let originKindKey: String?
        /// 適用された PID 定義の改訂番号ラベル（例: `"rev.3"`）です。未解決時は `nil` です。
        let revisionLabel: String?
        /// 補間・サンプリング間隔に関する注記です。
        let samplingNote: String?
        /// `ⓘ` 算出根拠インスペクターへ渡す純粋モデルです。
        let inspector: AnalysisCalculationInspectorPresentation

        /// `MetricTile` を生成します。
        ///
        /// 責務: 既存呼び出しとの後方互換のため `samplingNote` にデフォルト `nil` を提供します。
        init(
            id: String,
            hexCode: String,
            displayNameKey: String,
            unit: String,
            sampleCount: Int,
            sampleCountText: String,
            minText: String,
            medianText: String,
            p95Text: String,
            maxText: String,
            latestText: String,
            medianGapText: String,
            originKindKey: String?,
            revisionLabel: String?,
            inspector: AnalysisCalculationInspectorPresentation,
            samplingNote: String? = nil
        ) {
            self.id = id
            self.hexCode = hexCode
            self.displayNameKey = displayNameKey
            self.unit = unit
            self.sampleCount = sampleCount
            self.sampleCountText = sampleCountText
            self.minText = minText
            self.medianText = medianText
            self.p95Text = p95Text
            self.maxText = maxText
            self.latestText = latestText
            self.medianGapText = medianGapText
            self.originKindKey = originKindKey
            self.revisionLabel = revisionLabel
            self.inspector = inspector
            self.samplingNote = samplingNote
        }
    }

    /// Tier 2 動的セクションの見出しローカライズキーです。
    static let defaultSectionTitleKey = "analysis.phase4.dynamic_section.title"
    /// Tier 2 動的セクションの補足説明ローカライズキーです。
    static let defaultSectionSubtitleKey = "analysis.phase4.dynamic_section.subtitle"

    /// 対象の 5 系統カテゴリです。
    let category: OBDPIDCategory?
    /// セクション見出しのローカライズキーです。
    let sectionTitleKey: String
    /// セクション補足説明のローカライズキーです。
    let sectionSubtitleKey: String
    /// 表示対象のタイルが 1 件以上存在するかを示します（0 件時は `false`）。
    let isVisible: Bool
    /// 表示する Tier 2 動的指標タイル一覧です。
    let tiles: [MetricTile]
    /// P0 境界（`.experimental` / `.localCustom`）で分類前に除外したサンプル件数です。
    let excludedExperimentalOrLocalCount: Int
    /// 未分類として除外したサンプル件数です。
    let excludedUnclassifiedCount: Int

    /// `CategoryDynamicMetricSummary` から Tier 2 動的セクション表示モデルを構築します。
    ///
    /// 責務: 統計値・ギャップ文字列・定義由来・改訂番号・`ⓘ` インスペクターをプリミティブ表示値へ変換し、0 件時は非表示にします。
    /// - Parameters:
    ///   - summary: ドメイン層で算出された単一系統の Tier 2 動的指標サマリー（未取得時は `nil`）。
    ///   - definitions: インスペクター用の定義メタデータ補完マップ（任意）。
    /// - Returns: 0 件時 `isVisible == false` となる純粋プレゼンテーションモデル。
    static func build(
        from summary: CategoryDynamicMetricSummary?,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> AnalysisDynamicCategoryPresentation {
        guard let summary else {
            return AnalysisDynamicCategoryPresentation(
                category: nil,
                sectionTitleKey: defaultSectionTitleKey,
                sectionSubtitleKey: defaultSectionSubtitleKey,
                isVisible: false,
                tiles: [],
                excludedExperimentalOrLocalCount: 0,
                excludedUnclassifiedCount: 0
            )
        }
        let tiles = summary.items
            .filter { $0.originKind != .localCustom }
            .map { makeTile(from: $0, definitions: definitions) }
        return AnalysisDynamicCategoryPresentation(
            category: summary.category,
            sectionTitleKey: defaultSectionTitleKey,
            sectionSubtitleKey: defaultSectionSubtitleKey,
            isVisible: !tiles.isEmpty,
            tiles: tiles,
            excludedExperimentalOrLocalCount: summary.excludedExperimentalOrLocalCount,
            excludedUnclassifiedCount: summary.excludedUnclassifiedCount
        )
    }

    /// 単一の `CategoryDynamicMetricItem` からタイル表示モデルを生成します。
    ///
    /// 責務: 統計 5 値・サンプル数・中央間隔・由来キー・`rev.X` ラベル・算出根拠を整形します。
    private static func makeTile(
        from item: CategoryDynamicMetricItem,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> MetricTile {
        let safeSampleCount = max(0, item.sampleCount)
        return MetricTile(
            id: item.id,
            hexCode: item.request.formattedCode,
            displayNameKey: item.displayName,
            unit: item.unit,
            sampleCount: safeSampleCount,
            sampleCountText: "n = \(safeSampleCount)",
            minText: formatStatValue(item.minValue, unit: item.unit),
            medianText: formatStatValue(item.medianValue, unit: item.unit),
            p95Text: formatStatValue(item.p95Value, unit: item.unit),
            maxText: formatStatValue(item.maxValue, unit: item.unit),
            latestText: formatStatValue(item.latestValue, unit: item.unit),
            medianGapText: formatMedianGap(item.medianGapSeconds),
            originKindKey: originLocalizationKey(for: item.originKind),
            revisionLabel: item.definitionRevision.map { "rev.\($0)" },
            inspector: AnalysisCalculationInspectorPresentation.build(
                from: item.evidence,
                definitions: definitions
            ),
            samplingNote: item.evidence.limitations.first { $0.contains("サンプリング間隔") }
        )
    }

    /// 数値と単位を表示用文字列へ整形します。
    ///
    /// 責務: 未観測・非有限値は `"--"` とし、有限値は単位有無に応じた小数 1 桁文字列を返します。
    private static func formatStatValue(_ value: Double?, unit: String) -> String {
        guard let value, value.isFinite else { return "--" }
        let number = AnalysisMetricFormatter.fixedDecimal(value, fractionDigits: 1)
        let trimmedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedUnit.isEmpty ? number : "\(number) \(trimmedUnit)"
    }

    /// 実測中央サンプリング間隔を表示用文字列へ整形します。
    ///
    /// 責務: `nil` や負値・非有限値は `"--"` とし、秒・分単位で過不足ない精度に整えます。
    private static func formatMedianGap(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "--" }
        if seconds < 10.0 {
            return "\(AnalysisMetricFormatter.fixedDecimal(seconds, fractionDigits: 2)) s"
        }
        if seconds < 60.0 {
            return "\(AnalysisMetricFormatter.fixedDecimal(seconds, fractionDigits: 1)) s"
        }
        return AnalysisMetricFormatter.durationText(seconds)
    }

    /// PID 定義の由来区分をローカライズキーへ変換します。
    ///
    /// 責務: 公式／コミュニティ承認済みを安定した文言キーへ写像し、`.localCustom` は `nil` とします。
    private static func originLocalizationKey(for originKind: OBDPIDOriginKind) -> String? {
        switch originKind {
        case .officialAdmin: "analysis.inspector.origin.official_admin"
        case .communityApproved: "analysis.inspector.origin.community_approved"
        case .localCustom: nil
        }
    }
}
