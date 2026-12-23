#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone 全体解析ハブの最上部「観察安定指標」リングゲージカードです。
struct IOSAnalysisHubStabilityCard: View {
    /// 観察安定指標の表示データです。
    let summary: AnalysisHubPresentation.OverallStabilitySummary
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// リングゲージ・安定傾向バッジ・サマリー数値・算出根拠 `ⓘ` ボタンを描画します。
    ///
    /// 責務: 全体観察安定指標と統計概要を視覚的に提示し、算出根拠シート導線を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            HStack(alignment: .center, spacing: IOSAnalysisMetrics.cardPadding) {
                DesignCircularGaugeCanvas(
                    progress: (summary.score ?? 0) / 100.0,
                    centerText: summary.formattedScore,
                    subtitleText: summary.scoreScaleText,
                    accentColor: trendColor,
                    lineWidth: IOSAnalysisMetrics.hubGaugeLineWidth,
                    diameter: IOSAnalysisMetrics.hubGaugeDiameter
                )
                metricsSummaryColumn
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-analysis-hub-stability-card")
    }

    /// タイトル・安定傾向バッジ・`ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(summary.titleKey))
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: summary.trendLabelKey,
                    foregroundColor: trendColor,
                    backgroundColor: trendColor.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
                )
            }
            Spacer(minLength: 0)
            if let inspector = summary.inspector {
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
                .accessibilityIdentifier("ios-analysis-hub-stability-inspector")
            }
        }
    }

    /// 累計距離・有効系統数・サンプル数・注目トピック件数の縦列です。
    private var metricsSummaryColumn: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            DesignInlineReferenceRow(
                titleKey: "analysis.hub.overall_stability.distance",
                valueText: summary.totalDistanceText
            )
            DesignInlineReferenceRow(
                titleKey: "analysis.hub.overall_stability.active_systems",
                valueText: "\(summary.activeSystemCount) / 5"
            )
            DesignInlineReferenceRow(
                titleKey: "analysis.hub.overall_stability.sample_count",
                valueText: "\(summary.totalSampleCount)"
            )
            DesignInlineReferenceRow(
                titleKey: "analysis.hub.overall_stability.attention_topics",
                valueText: "\(summary.totalAttentionTopicCount)"
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 安定傾向に応じた強調色です。
    private var trendColor: Color {
        switch summary.trend {
        case .stable: DesignColorTokens.connectedGreen
        case .attentionRecommended: DesignColorTokens.warningPeakOrange
        case .insufficientData: DesignColorTokens.textSecondary
        }
    }
}
#endif
