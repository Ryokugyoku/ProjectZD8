#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 全体解析ハブの最上部「観察安定指標」リングゲージ＋サマリー＋`ⓘ` 根拠ポップオーバーカードです。
struct MacOSAnalysisHubStabilityCard: View {
    /// ハブの全体観察安定指標表示モデルです。
    let summary: AnalysisHubPresentation.OverallStabilitySummary
    /// `ⓘ` 算出根拠ポップオーバーの表示状態です。
    @State private var isInspectorPresented = false

    /// 観察安定指標ゲージ・傾向バッジ・主要集計タイル・`ⓘ` ボタンを描画します。
    ///
    /// 責務: 全 5 系統統合の観察安定指標を視覚化し、算出根拠をインスペクターで提示します。
    var body: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.xl) {
            DesignCircularGaugeCanvas(
                progress: normalizedProgress,
                centerText: summary.formattedScore,
                subtitleText: summary.scoreScaleText,
                accentColor: trendColor,
                lineWidth: MacOSAnalysisMetrics.hubGaugeLineWidth,
                diameter: MacOSAnalysisMetrics.hubGaugeDiameter
            )

            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                headerRow
                metricsGrid
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-hub-stability-card")
    }

    /// 指標見出し・安定傾向バッジ・右上 `ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(summary.titleKey))
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            DesignStatusCapsuleBadge(
                titleKey: summary.trendLabelKey,
                foregroundColor: trendColor,
                backgroundColor: trendColor.opacity(0.14)
            )

            Spacer(minLength: DesignSpacingTokens.xs)

            if let inspector = summary.inspector {
                inspectorButton(inspector: inspector)
            }
        }
    }

    /// 累計走行距離・有効系統数・総サンプル数・確認目安件数の補助指標グリッドです。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.hub.metric.total_distance",
                valueText: summary.totalDistanceText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.hub.metric.active_systems",
                valueText: "\(summary.activeSystemCount) / 5"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.hub.metric.total_samples",
                valueText: "\(summary.totalSampleCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.hub.metric.attention_topics",
                valueText: "\(summary.totalAttentionTopicCount)",
                badgeKey: summary.totalAttentionTopicCount > 0 ? summary.trendLabelKey : nil,
                badgeColor: DesignColorTokens.warningPeakOrange
            )
        }
    }

    /// 右上 `ⓘ` 算出根拠ボタンとポップオーバーです。
    ///
    /// 責務: タップで `DesignCalculationInspectorPopover` を開閉します。
    private func inspectorButton(inspector: AnalysisCalculationInspectorPresentation) -> some View {
        Button {
            isInspectorPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(
                    width: MacOSAnalysisMetrics.inspectorButtonSize,
                    height: MacOSAnalysisMetrics.inspectorButtonSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityIdentifier("macos-analysis-hub-stability-inspector")
        .popover(isPresented: $isInspectorPresented, arrowEdge: .trailing) {
            DesignCalculationInspectorPopover(
                item: MacOSAnalysisInspectorAdapter.makeItem(from: inspector, id: "hub-overall-stability"),
                onClose: { isInspectorPresented = false }
            )
        }
    }

    /// 0...100 スコアを `0.0...1.0` に正規化した進捗値です。
    private var normalizedProgress: Double {
        guard let score = summary.score, score.isFinite else { return 0 }
        return min(max(score / 100.0, 0), 1)
    }

    /// 安定傾向区分に対応するアクセントカラーです。
    private var trendColor: Color {
        switch summary.trend {
        case .stable: DesignColorTokens.accentCyan
        case .attentionRecommended: DesignColorTokens.warningPeakOrange
        case .insufficientData: DesignColorTokens.textTertiary
        }
    }
}
#endif
