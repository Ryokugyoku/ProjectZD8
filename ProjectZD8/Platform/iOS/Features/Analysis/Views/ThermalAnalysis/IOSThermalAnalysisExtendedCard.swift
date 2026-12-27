#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone 熱マネジメント解析（#14）の Tier 1 拡張診断カード（触媒・MT/デフ油温・IC・DPF・ファン）です。
///
/// AT 油温（#15 正本）は表示対象外とし、Capability 対応かつ観測済み指標のみを表示します。
struct IOSThermalAnalysisExtendedCard: View {
    /// 熱マネジメント拡張診断プレゼンテーションです。
    let presentation: ThermalExtendedAnalysisPresentation
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// 表示対象となる熱拡張指標一覧です（AT 油温を防御的に除外します）。
    private var displayMetrics: [ThermalExtendedAnalysisPresentation.ExtendedMetricCard] {
        presentation.visibleMetrics.filter { $0.canonicalMetricKey != .atFluidTemperature }
    }

    /// 2 カラムの指標グリッド定義です。
    private let gridColumns = [
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
    ]

    /// 熱マネジメント拡張カードを描画します（表示対象 0 件時は完全非表示）。
    ///
    /// 責務: 5 拡張指標のうち Capability 対応・観測項目のみを統一フォーマットで提示します。
    var body: some View {
        if !displayMetrics.isEmpty {
            VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
                Text(LocalizedStringKey(presentation.sectionTitleKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                ForEach(displayMetrics) { metric in
                    metricRow(metric)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(IOSAnalysisMetrics.cardPadding)
            .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
            .accessibilityIdentifier("ios-thermal-extended-card")
        }
    }

    /// 単一の熱拡張指標タイルを描画します。
    ///
    /// 責務: 見出し・リビジョンピル・`ⓘ`・未観測バッジ・統計 4 値・メタ情報フッターを整列配置します。
    private func metricRow(_ metric: ThermalExtendedAnalysisPresentation.ExtendedMetricCard) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            rowHeader(metric)
            if !metric.hasData {
                unobservedBadge(metric.statusKey ?? "analysis.phase4.badge.unobserved")
            }
            LazyVGrid(columns: gridColumns, spacing: IOSAnalysisMetrics.gridSpacing) {
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.thermal.extended.median", valueText: metric.medianText)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.thermal.extended.p95", valueText: metric.p95Text)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.thermal.extended.peak", valueText: metric.maxText)
                DesignKeyValueMetricTile(titleKey: "analysis.phase4.thermal.extended.latest", valueText: metric.latestText)
            }
            rowFooter(metric)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundElevated, in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius))
        .overlay {
            DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius)
                .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
    }

    /// 行見出し・定義リビジョンピル・`ⓘ` ボタンです。
    private func rowHeader(_ metric: ThermalExtendedAnalysisPresentation.ExtendedMetricCard) -> some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(metric.titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if let revision = metric.definitionRevisionText {
                Text(verbatim: revision)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .padding(.horizontal, DesignSpacingTokens.xs)
                    .padding(.vertical, 2)
                    .background(
                        DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity),
                        in: Capsule()
                    )
            }
            if let inspector = metric.inspector {
                Button {
                    onInspect(inspector)
                } label: {
                    Image(systemName: "info.circle")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(Text("analysis.inspector.title"))
            }
        }
    }

    /// サンプル数・実測中央間隔・由来・補間限界注記のフッターです。
    private func rowFooter(_ metric: ThermalExtendedAnalysisPresentation.ExtendedMetricCard) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: metric.sampleCountText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                if let medianGap = metric.medianGapText {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text("analysis.phase4.dynamic_section.stat.median_gap")
                        Text(verbatim: medianGap)
                            .designNumericFont(DesignTypographyTokens.caption)
                    }
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                }
                Spacer(minLength: 0)
                if let originKey = metric.originKindKey {
                    Text(LocalizedStringKey(originKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            if let samplingNote = metric.samplingNote {
                Text(verbatim: samplingNote)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 期間内データ不足（未観測）のグレーバッジです。
    private func unobservedBadge(_ key: String) -> some View {
        DesignStatusCapsuleBadge(
            titleKey: key,
            foregroundColor: DesignColorTokens.textSecondary,
            backgroundColor: DesignColorTokens.textSecondary.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
        )
    }
}
#endif
