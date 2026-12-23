#if os(iOS)
import SwiftUI

/// エンジン解析の「上流・下流 O2 センサー揺らぎ比」カードです。
struct IOSEngineAnalysisO2Card: View {
    /// O2 センサー揺らぎ比の表示モデルです。
    let section: EngineAnalysisPresentation.OxygenSensorSection
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// タイトル・信号種別バッジ・`ⓘ` ボタン・揺らぎ比および上下流標準偏差を描画します。
    ///
    /// 責務: 上下流両 O2 センサーが揃う場合にのみ揺らぎ比を客観表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                    GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                    GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
                ],
                spacing: IOSAnalysisMetrics.gridSpacing
            ) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.engine.o2.ratio",
                    valueText: section.fluctuationRatioText ?? "--"
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.engine.o2.upstream_stddev",
                    valueText: section.upstreamStdDevText ?? "--"
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.engine.o2.downstream_stddev",
                    valueText: section.downstreamStdDevText ?? "--"
                )
            }
            Text(verbatim: "n = \(section.upstreamSampleCount) / \(section.downstreamSampleCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-engine-o2-card")
    }

    /// タイトル・信号種別バッジ・右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.engine.o2_fluctuation.title")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let signalKey = section.signalKindKey {
                    DesignStatusCapsuleBadge(
                        titleKey: signalKey,
                        foregroundColor: DesignColorTokens.accentCyan,
                        backgroundColor: DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
                    )
                }
            }
            Spacer(minLength: 0)
            if let inspector = section.inspector {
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
}
#endif
