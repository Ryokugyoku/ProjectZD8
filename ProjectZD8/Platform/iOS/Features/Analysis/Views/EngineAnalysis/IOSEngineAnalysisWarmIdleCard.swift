#if os(iOS)
import SwiftUI

/// エンジン解析の「暖気後アイドリング定点観察」カードです。
struct IOSEngineAnalysisWarmIdleCard: View {
    /// 暖気後アイドル表示モデルです。
    let section: EngineAnalysisPresentation.WarmIdleSection
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// タイトル・`ⓘ` ボタン・6 項目の定常アイドル指標タイルを描画します。
    ///
    /// 責務: 定常アイドル区間の回転ブレ・吸気負圧・トリム・進角を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            if section.hasData {
                metricTiles
                Text(verbatim: "n = \(section.sampleCount)")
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
        .accessibilityIdentifier("ios-engine-warm-idle-card")
    }

    /// タイトルと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text("analysis.engine.warm_idle.title")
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

    /// 2 カラムのアイドル統計タイル群です。
    private var metricTiles: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
            ],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(titleKey: "analysis.engine.warm_idle.avg_rpm", valueText: section.averageRPMText ?? "--")
            DesignKeyValueMetricTile(titleKey: "analysis.engine.warm_idle.rpm_stddev", valueText: section.rpmStdDevText ?? "--")
            if let map = section.averageMAPText {
                DesignKeyValueMetricTile(titleKey: "analysis.engine.warm_idle.avg_map", valueText: map)
            }
            if let ltft = section.averageLTFTText {
                DesignKeyValueMetricTile(titleKey: "analysis.engine.warm_idle.avg_ltft", valueText: ltft)
            }
            if let stft = section.averageSTFTText {
                DesignKeyValueMetricTile(titleKey: "analysis.engine.warm_idle.avg_stft", valueText: stft)
            }
            if let advance = section.averageTimingAdvanceText {
                DesignKeyValueMetricTile(titleKey: "analysis.engine.warm_idle.avg_timing", valueText: advance)
            }
        }
    }
}
#endif
