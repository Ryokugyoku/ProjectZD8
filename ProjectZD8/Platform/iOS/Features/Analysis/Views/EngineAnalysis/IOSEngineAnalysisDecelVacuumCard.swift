#if os(iOS)
import SwiftUI

/// エンジン解析の「減速時吸気負圧観察」カードです。
struct IOSEngineAnalysisDecelVacuumCard: View {
    /// 減速負圧表示モデルです。
    let section: EngineAnalysisPresentation.DecelerationVacuumSection
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// タイトル・`ⓘ` ボタン・最小/平均吸気負圧タイルを描画します。
    ///
    /// 責務: `01/0B`（MAP）対応車両の減速時負圧観察値を提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            if section.hasData {
                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                        GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
                    ],
                    spacing: IOSAnalysisMetrics.gridSpacing
                ) {
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.engine.decel.min_map",
                        valueText: section.minimumMAPText ?? "--"
                    )
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.engine.decel.avg_map",
                        valueText: section.averageMAPText ?? "--"
                    )
                }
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
        .accessibilityIdentifier("ios-engine-decel-vacuum-card")
    }

    /// タイトルと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text("analysis.engine.deceleration_vacuum.title")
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
}
#endif
