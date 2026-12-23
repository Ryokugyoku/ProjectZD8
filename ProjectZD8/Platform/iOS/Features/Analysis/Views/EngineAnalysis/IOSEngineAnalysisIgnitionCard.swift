#if os(iOS)
import Charts
import SwiftUI
import ZD8Domain

/// エンジン解析の「高負荷時点火時期マージン」カードです。
struct IOSEngineAnalysisIgnitionCard: View {
    /// 点火時期マージン表示モデルです。
    let section: EngineAnalysisPresentation.IgnitionMarginSection
    /// グラフ描画用の数値データです。
    let ignitionData: EngineCombustionAnalysisResult.IgnitionTimingMarginObservation
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// タイトル・`ⓘ` ボタン・進角レンジチャート・最小/平均/最大タイルを描画します。
    ///
    /// 責務: 高負荷運転時の点火進角帯域と最小進角（最遅角側）を客観表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            if section.hasData {
                if let minDeg = ignitionData.minimumTimingAdvanceDegrees,
                   let maxDeg = ignitionData.maximumTimingAdvanceDegrees,
                   let avgDeg = ignitionData.averageTimingAdvanceDegrees,
                   minDeg.isFinite, maxDeg.isFinite, avgDeg.isFinite {
                    rangeChart(minDeg: minDeg, avgDeg: avgDeg, maxDeg: maxDeg)
                }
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
        .accessibilityIdentifier("ios-engine-ignition-card")
    }

    /// タイトルと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text("analysis.engine.ignition_margin.title")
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

    /// 最小〜最大進角レンジと平均値を表す水平チャートです。
    ///
    /// 責務: 高負荷帯における進角幅の広がりを視覚化します。
    private func rangeChart(minDeg: Double, avgDeg: Double, maxDeg: Double) -> some View {
        let lower = min(minDeg, maxDeg)
        let upper = max(minDeg, maxDeg)
        return Chart {
            BarMark(
                xStart: .value("Min", lower),
                xEnd: .value("Max", upper),
                y: .value("Band", "Advance")
            )
            .foregroundStyle(DesignColorTokens.accentCyan.opacity(0.35))
            .cornerRadius(DesignRadiusTokens.sm)

            PointMark(
                x: .value("Avg", avgDeg),
                y: .value("Band", "Advance")
            )
            .foregroundStyle(DesignColorTokens.accentCyan)
            .symbolSize(80)
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(verbatim: "\(Int(number.rounded()))°")
                            .designNumericFont(DesignTypographyTokens.caption)
                    }
                }
            }
        }
        .frame(height: 64)
    }

    /// 最小・平均・最大進角の 3 列タイルです。
    private var metricTiles: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
            ],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(titleKey: "analysis.engine.ignition.min", valueText: section.minimumAdvanceText ?? "--")
            DesignKeyValueMetricTile(titleKey: "analysis.engine.ignition.avg", valueText: section.averageAdvanceText ?? "--")
            DesignKeyValueMetricTile(titleKey: "analysis.engine.ignition.max", valueText: section.maximumAdvanceText ?? "--")
        }
    }
}
#endif
