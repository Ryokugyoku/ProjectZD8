#if os(macOS)
import SwiftUI

/// macOS 熱マネジメント解析画面の「冷却リカバリー速度」観察カードです。
struct MacOSThermalAnalysisCoolingRecoveryCard: View {
    /// 冷却リカバリーセクションの純粋表示データです。
    let section: ThermalAnalysisPresentation.CoolingRecoverySection
    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 有効エピソード数・水温/油温降下速度と `ⓘ` インスペクターを描画します。
    ///
    /// 責務: 高温・高負荷走行後の巡航リカバリー区間における冷却速度を提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasEpisodes {
                metricsGrid
                Text(verbatim: "n = \(section.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                Text(LocalizedStringKey("analysis.thermal.cooling_recovery.no_episodes"))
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
        .accessibilityIdentifier("macos-thermal-cooling-recovery-card")
    }

    /// タイトルと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.thermal.cooling_recovery.title"), systemImage: "thermometer.snowflake")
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
                    item: MacOSAnalysisInspectorAdapter.makeItem(from: section.inspector, id: "thermal-cooling-recovery"),
                    onClose: { isInspectorPresented = false }
                )
            }
        }
    }

    /// 水温・油温降下速度とエピソード数のタイル群です。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cooling_recovery.episode_count",
                valueText: "\(section.recoveryEpisodeCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cooling_recovery.avg_coolant_drop",
                valueText: section.averageCoolantDropRateText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cooling_recovery.max_coolant_drop",
                valueText: section.maximumCoolantDropRateText ?? "--"
            )
            if let avgOil = section.averageOilDropRateText {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.thermal.cooling_recovery.avg_oil_drop",
                    valueText: avgOil
                )
            }
            if let maxOil = section.maximumOilDropRateText {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.thermal.cooling_recovery.max_oil_drop",
                    valueText: maxOil
                )
            }
        }
    }
}
#endif
