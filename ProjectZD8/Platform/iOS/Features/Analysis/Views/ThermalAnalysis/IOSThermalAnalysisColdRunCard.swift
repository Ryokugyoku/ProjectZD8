#if os(iOS)
import SwiftUI

/// 熱マネジメント詳細の「未暖気高回転・高負荷観察」カードです。
struct IOSThermalAnalysisColdRunCard: View {
    /// 未暖気高回転・高負荷セクションの表示モデルです。
    let section: ThermalAnalysisPresentation.ColdRunStressSection
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// タイトル・`ⓘ` ボタン・発生回数・累積時間・最大 RPM/負荷・しきい値温度を描画します。
    ///
    /// 責務: 未暖気状態での高回転／高負荷イベントの客観的記録値を提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            if section.hasData {
                metricTiles
                Text(verbatim: "n = \(section.matchedSampleCount) / \(section.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            } else {
                Text("analysis.hub.system.insufficient_data")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-thermal-cold-run-card")
    }

    /// タイトルと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text("analysis.thermal.cold_run_stress.title")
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

    /// 2 カラムの未暖気高負荷指標タイル群です。
    private var metricTiles: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
            ],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(titleKey: "analysis.thermal.cold_run.event_count", valueText: "\(section.eventCount)")
            DesignKeyValueMetricTile(titleKey: "analysis.thermal.cold_run.duration", valueText: section.totalDurationText)
            DesignKeyValueMetricTile(titleKey: "analysis.thermal.cold_run.threshold", valueText: section.thresholdText)
            if let maxRPM = section.maximumRPMText {
                DesignKeyValueMetricTile(titleKey: "analysis.thermal.cold_run.max_rpm", valueText: maxRPM)
            }
            if let maxLoad = section.maximumLoadText {
                DesignKeyValueMetricTile(titleKey: "analysis.thermal.cold_run.max_load", valueText: maxLoad)
            }
        }
    }
}
#endif
