#if os(macOS)
import SwiftUI

/// macOS 熱マネジメント解析画面の「未暖気高回転・高負荷」観察カードです。
struct MacOSThermalAnalysisColdRunCard: View {
    /// 未暖気ストレスセクションの純粋表示データです。
    let section: ThermalAnalysisPresentation.ColdRunStressSection
    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 発生回数・累積継続時間・最大回転数/負荷・適用しきい値と `ⓘ` を描画します。
    ///
    /// 責務: 暖気完了前の高回転・高負荷イベント集計を客観的数値として提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                metricsGrid
                Text(verbatim: "n = \(section.matchedSampleCount) / \(section.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                Text(LocalizedStringKey("analysis.thermal.section.no_samples"))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(DesignSpacingTokens.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        DesignColorTokens.backgroundGrouped,
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    )
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-thermal-cold-run-card")
    }

    /// タイトルと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.thermal.cold_run_stress.title"), systemImage: "snowflake")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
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
            .popover(isPresented: $isInspectorPresented, arrowEdge: .trailing) {
                DesignCalculationInspectorPopover(
                    item: MacOSAnalysisInspectorAdapter.makeItem(from: section.inspector, id: "thermal-cold-run"),
                    onClose: { isInspectorPresented = false }
                )
            }
        }
    }

    /// 未暖気指標タイル群です。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cold_run.event_count",
                valueText: "\(section.eventCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cold_run.total_duration",
                valueText: section.totalDurationText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cold_run.max_rpm",
                valueText: section.maximumRPMText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cold_run.max_load",
                valueText: section.maximumLoadText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cold_run.threshold",
                valueText: section.thresholdText
            )
        }
    }
}
#endif
