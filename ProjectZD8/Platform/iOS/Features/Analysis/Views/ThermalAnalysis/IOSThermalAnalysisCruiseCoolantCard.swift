#if os(iOS)
import SwiftUI
import ZD8Domain

/// 熱マネジメント詳細の「巡航時水温安定帯」カードです。
struct IOSThermalAnalysisCruiseCoolantCard: View {
    /// 巡航水温安定帯セクションの表示モデルです。
    let section: ThermalAnalysisPresentation.CruiseCoolantSection
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// タイトル・傾向バッジ・`ⓘ` ボタン・平均/標準偏差/最小/最大水温を描画します。
    ///
    /// 責務: 巡航条件における冷却水温の安定帯傾向と統計値を客観表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            Text(LocalizedStringKey(section.tendencyDetailKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if section.hasData {
                metricTiles
                Text(verbatim: "n = \(section.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-thermal-cruise-coolant-card")
    }

    /// タイトル・傾向バッジ・右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.thermal.cruise_coolant.title")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: section.tendencyBadgeKey,
                    foregroundColor: tendencyColor,
                    backgroundColor: tendencyColor.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
                )
            }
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

    /// 平均・標準偏差・最小・最大水温の 2 カラムタイル群です。
    private var metricTiles: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
            ],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(titleKey: "analysis.thermal.cruise.avg", valueText: section.averageCoolantText ?? "--")
            DesignKeyValueMetricTile(titleKey: "analysis.thermal.cruise.stddev", valueText: section.standardDeviationText ?? "--")
            DesignKeyValueMetricTile(titleKey: "analysis.thermal.cruise.min", valueText: section.minimumCoolantText ?? "--")
            DesignKeyValueMetricTile(titleKey: "analysis.thermal.cruise.max", valueText: section.maximumCoolantText ?? "--")
        }
    }

    /// 巡航水温傾向に応じた強調色です。
    private var tendencyColor: Color {
        switch section.tendency {
        case .insufficientData: DesignColorTokens.textSecondary
        case .stableBand: DesignColorTokens.connectedGreen
        case .overcoolingTendency, .elevatedTemperatureTendency, .wideFluctuation:
            DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
