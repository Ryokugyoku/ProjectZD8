#if os(iOS)
import SwiftUI

/// 5 系統解析画面（#13〜#17）の Tier 2 汎用動的指標セクションを描画する iOS 共通カードです。
struct IOSAnalysisDynamicMetricsCard: View {
    /// 各系統の動的指標表現を共通描画するための中間表示項目です。
    private struct Entry: Equatable, Identifiable {
        /// 識別子・コード・見出し・サンプル数・統計 5 値・中央間隔・由来・改訂・注記・根拠です。
        let id: String
        let hexCode: String
        let displayNameKey: String
        let sampleCountText: String
        let minText: String
        let medianText: String
        let p95Text: String
        let maxText: String
        let latestText: String
        let medianGapText: String?
        let originKindKey: String?
        let revisionLabel: String?
        let samplingNote: String?
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// セクション見出し・補足説明・可視性・項目一覧・`ⓘ` コールバックです。
    private let titleKey: String
    private let subtitleKey: String?
    private let isVisible: Bool
    private let entries: [Entry]
    private let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// `AnalysisDynamicCategoryPresentation` から共通動的カードを生成します。
    ///
    /// 責務: 汎用カテゴリ別動的プレゼンテーションの表示項目をカードへ接続します。
    init(
        presentation: AnalysisDynamicCategoryPresentation,
        onInspect: @escaping (AnalysisCalculationInspectorPresentation) -> Void
    ) {
        self.titleKey = presentation.sectionTitleKey
        self.subtitleKey = presentation.sectionSubtitleKey
        self.isVisible = presentation.isVisible
        self.entries = presentation.tiles.map { tile in
            Entry(
                id: tile.id, hexCode: tile.hexCode, displayNameKey: tile.displayNameKey,
                sampleCountText: tile.sampleCountText, minText: tile.minText, medianText: tile.medianText,
                p95Text: tile.p95Text, maxText: tile.maxText, latestText: tile.latestText,
                medianGapText: tile.medianGapText, originKindKey: tile.originKindKey,
                revisionLabel: tile.revisionLabel, samplingNote: nil, inspector: tile.inspector
            )
        }
        self.onInspect = onInspect
    }

    /// `EngineExtendedAnalysisPresentation.DynamicMetricsSection` から共通動的カードを生成します。
    ///
    /// 責務: エンジン系統の残余 Tier 2 動的指標一覧を共通カード項目へ写像します。
    init(
        section: EngineExtendedAnalysisPresentation.DynamicMetricsSection,
        onInspect: @escaping (AnalysisCalculationInspectorPresentation) -> Void
    ) {
        self.titleKey = section.titleKey
        self.subtitleKey = AnalysisDynamicCategoryPresentation.defaultSectionSubtitleKey
        self.isVisible = section.isVisible
        self.entries = section.items.map { item in
            Entry(
                id: item.id, hexCode: item.formattedCode, displayNameKey: item.titleKey,
                sampleCountText: item.stats.sampleCountText, minText: item.stats.minText,
                medianText: item.stats.medianText, p95Text: item.stats.p95Text,
                maxText: item.stats.maxText, latestText: item.stats.latestText,
                medianGapText: item.stats.medianGapText, originKindKey: item.stats.originKindKey,
                revisionLabel: item.stats.definitionRevisionText, samplingNote: item.stats.samplingNote,
                inspector: item.stats.inspector
            )
        }
        self.onInspect = onInspect
    }

    /// `ThermalExtendedAnalysisPresentation.DynamicMetricsSection` から共通動的カードを生成します。
    ///
    /// 責務: 熱マネジメント系統の残余 Tier 2 動的指標一覧を共通カード項目へ写像します。
    init(
        section: ThermalExtendedAnalysisPresentation.DynamicMetricsSection,
        onInspect: @escaping (AnalysisCalculationInspectorPresentation) -> Void
    ) {
        self.titleKey = section.titleKey
        self.subtitleKey = AnalysisDynamicCategoryPresentation.defaultSectionSubtitleKey
        self.isVisible = section.isVisible
        self.entries = section.items.map { item in
            Entry(
                id: item.id, hexCode: item.formattedCode, displayNameKey: item.titleKey,
                sampleCountText: item.sampleCountText, minText: item.minText, medianText: item.medianText,
                p95Text: item.p95Text, maxText: item.maxText, latestText: item.latestText,
                medianGapText: item.medianGapText, originKindKey: item.originKindKey,
                revisionLabel: item.definitionRevisionText, samplingNote: item.samplingNote,
                inspector: item.inspector
            )
        }
        self.onInspect = onInspect
    }

    /// Tier 2 動的指標カードを描画します（0 件時は完全非表示）。
    ///
    /// 責務: 見出し・各動的指標の統計タイル・サンプル数・中央間隔・`ⓘ` 導線を配置します。
    var body: some View {
        if isVisible, !entries.isEmpty {
            VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
                sectionHeader
                ForEach(entries) { entry in
                    metricTile(entry)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(IOSAnalysisMetrics.cardPadding)
            .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
            .accessibilityIdentifier("ios-analysis-dynamic-metrics-card")
        }
    }

    /// セクション見出しと補足説明です。
    private var sectionHeader: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if let subtitleKey {
                Text(LocalizedStringKey(subtitleKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 単一動的指標タイルの行コンテナです。
    ///
    /// 責務: 16 進コード・名称・改訂番号・`ⓘ`・5 統計値・フッターメタ情報を 1 タイルへ整列します。
    private func metricTile(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            tileHeader(entry)
            statGrid(entry)
            tileFooter(entry)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundElevated, in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius))
        .overlay {
            DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius)
                .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
    }

    /// タイル上段（16 進コード・指標名・改訂番号・`ⓘ` ボタン）です。
    private func tileHeader(_ entry: Entry) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            cyanPill(entry.hexCode)
            Text(LocalizedStringKey(entry.displayNameKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let revisionLabel = entry.revisionLabel {
                cyanPill(revisionLabel)
            }
            if let inspector = entry.inspector {
                Button {
                    onInspect(inspector)
                } label: {
                    Image(systemName: "info.circle")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("analysis.inspector.title"))
            }
        }
    }

    /// 統計 5 値（最小・中央値・P95・最大・最新）の 3 列グリッドです。
    private func statGrid(_ entry: Entry) -> some View {
        let items: [(key: String, value: String)] = [
            ("analysis.phase4.dynamic_section.stat.min", entry.minText),
            ("analysis.phase4.dynamic_section.stat.median", entry.medianText),
            ("analysis.phase4.dynamic_section.stat.p95", entry.p95Text),
            ("analysis.phase4.dynamic_section.stat.max", entry.maxText),
            ("analysis.phase4.dynamic_section.stat.latest", entry.latestText)
        ]
        let columns = Array(repeating: GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing), count: 3)
        return LazyVGrid(columns: columns, spacing: IOSAnalysisMetrics.gridSpacing) {
            ForEach(items, id: \.key) { item in
                DesignKeyValueMetricTile(titleKey: item.key, valueText: item.value)
            }
        }
    }

    /// サンプル数・実測中央間隔・由来・補間限界注記のフッターです。
    private func tileFooter(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: entry.sampleCountText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                if let medianGapText = entry.medianGapText {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text("analysis.phase4.dynamic_section.stat.median_gap")
                        Text(verbatim: medianGapText)
                            .designNumericFont(DesignTypographyTokens.caption)
                    }
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                }
                Spacer(minLength: 0)
                if let originKindKey = entry.originKindKey {
                    Text(LocalizedStringKey(originKindKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            if let samplingNote = entry.samplingNote {
                Text(verbatim: samplingNote)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 16 進コードおよび改訂番号を示す等幅シアンピルです。
    private func cyanPill(_ text: String) -> some View {
        Text(verbatim: text)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .padding(.horizontal, DesignSpacingTokens.xs)
            .padding(.vertical, 2)
            .background(
                DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity),
                in: Capsule()
            )
    }
}
#endif
