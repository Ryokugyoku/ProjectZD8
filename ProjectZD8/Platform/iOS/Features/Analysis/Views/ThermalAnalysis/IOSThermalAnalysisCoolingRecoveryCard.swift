#if os(iOS)
import SwiftUI

/// 熱マネジメント詳細の「冷却リカバリー速度」カードです。
struct IOSThermalAnalysisCoolingRecoveryCard: View {
    /// 冷却リカバリーセクションの表示モデルです。
    let section: ThermalAnalysisPresentation.CoolingRecoverySection
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// タイトル・`ⓘ` ボタン・抽出区間数・水温/油温降下速度を描画します。
    ///
    /// 責務: 負荷低下時の水温・油温の冷却降下速度を客観表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            if section.hasEpisodes {
                metricTiles
                Text(verbatim: "n = \(section.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            } else {
                Text("analysis.thermal.cooling_recovery.no_episodes")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-thermal-cooling-recovery-card")
    }

    /// タイトルと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text("analysis.thermal.cooling_recovery.title")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button {
                onInspect(section.inspector)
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

    /// 冷却リカバリー統計の 2 カラムタイル群です。
    private var metricTiles: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
            ],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cooling_recovery.episodes",
                valueText: "\(section.recoveryEpisodeCount)"
            )
            if let avgCoolant = section.averageCoolantDropRateText {
                DesignKeyValueMetricTile(titleKey: "analysis.thermal.cooling_recovery.coolant_avg", valueText: avgCoolant)
            }
            if let maxCoolant = section.maximumCoolantDropRateText {
                DesignKeyValueMetricTile(titleKey: "analysis.thermal.cooling_recovery.coolant_max", valueText: maxCoolant)
            }
            if let avgOil = section.averageOilDropRateText {
                DesignKeyValueMetricTile(titleKey: "analysis.thermal.cooling_recovery.oil_avg", valueText: avgOil)
            }
            if let maxOil = section.maximumOilDropRateText {
                DesignKeyValueMetricTile(titleKey: "analysis.thermal.cooling_recovery.oil_max", valueText: maxOil)
            }
        }
    }
}
#endif
