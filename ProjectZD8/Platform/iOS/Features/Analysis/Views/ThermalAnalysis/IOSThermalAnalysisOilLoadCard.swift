#if os(iOS)
import Charts
import SwiftUI

/// 熱マネジメント詳細の「油温熱負荷指数＆帯別棒グラフ」カードです。
struct IOSThermalAnalysisOilLoadCard: View {
    /// 油温熱負荷セクションの表示モデルです。
    let section: ThermalAnalysisPresentation.OilThermalLoadSection
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// 帯別棒グラフの 1 項目です。
    private struct BandEntry: Identifiable {
        /// 一意識別子です。
        let id: String
        /// 帯名称のローカライズキーです。
        let titleKey: String
        /// 滞在比率（0...100%）です。
        let percent: Double
        /// 滞在比率文字列です。
        let percentText: String
        /// 滞在時間文字列です。
        let durationText: String
        /// 帯別アクセント色です。
        let color: Color
    }

    /// 3 温度帯のチャート表示データ列です。
    private var bandEntries: [BandEntry] {
        [
            BandEntry(
                id: "normal",
                titleKey: "analysis.thermal.band.normal",
                percent: section.normalRatio * 100.0,
                percentText: section.normalRatioPercentText,
                durationText: section.normalDurationText,
                color: DesignColorTokens.accentCyan
            ),
            BandEntry(
                id: "warning",
                titleKey: "analysis.thermal.band.warning",
                percent: section.warningRatio * 100.0,
                percentText: section.warningRatioPercentText,
                durationText: section.warningDurationText,
                color: DesignColorTokens.warningPeakOrange
            ),
            BandEntry(
                id: "severe",
                titleKey: "analysis.thermal.band.severe",
                percent: section.severeRatio * 100.0,
                percentText: section.severeRatioPercentText,
                durationText: section.severeDurationText,
                color: DesignColorTokens.destructiveRed
            )
        ]
    }

    /// 熱負荷指数・Swift Charts 帯別棒グラフ・最高/平均油温・滞在時間一覧を描画します。
    ///
    /// 責務: 油温 `01/5C` の帯別滞在比率と累積熱負荷指数を視覚的に提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            if section.hasData {
                indexAndTempRow
                bandChart
                bandLegendRows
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
        .accessibilityIdentifier("ios-thermal-oil-load-card")
    }

    /// タイトルと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Text("analysis.thermal.oil_heat_load.title")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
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

    /// 累積熱負荷指数・最高油温・平均油温の概要行です。
    private var indexAndTempRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: section.formattedHeatLoadValue)
                    .designNumericFont(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: section.heatLoadScaleText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                if let maxTemp = section.maximumOilTemperatureText {
                    DesignInlineReferenceRow(titleKey: "analysis.thermal.oil.max_temp", valueText: maxTemp)
                }
                if let avgTemp = section.averageOilTemperatureText {
                    DesignInlineReferenceRow(titleKey: "analysis.thermal.oil.avg_temp", valueText: avgTemp)
                }
            }
        }
    }

    /// Swift Charts `BarMark` による 3 温度帯比率棒グラフです。
    private var bandChart: some View {
        Chart(bandEntries) { entry in
            BarMark(
                x: .value("Band", entry.id),
                y: .value("%", entry.percent)
            )
            .foregroundStyle(entry.color)
            .cornerRadius(DesignRadiusTokens.sm)
        }
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: bandEntries.map(\.id)) { value in
                AxisValueLabel {
                    if let id = value.as(String.self),
                       let entry = bandEntries.first(where: { $0.id == id }) {
                        Text(LocalizedStringKey(entry.titleKey))
                            .font(DesignTypographyTokens.caption)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(verbatim: "\(Int(number.rounded()))%")
                            .designNumericFont(DesignTypographyTokens.caption)
                    }
                }
            }
        }
        .frame(height: IOSAnalysisMetrics.chartHeight)
    }

    /// 帯別滞在時間・百分率の明細行です。
    private var bandLegendRows: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            ForEach(bandEntries) { entry in
                HStack(spacing: DesignSpacingTokens.sm) {
                    Circle()
                        .fill(entry.color)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey(entry.titleKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Spacer(minLength: 0)
                    Text(verbatim: "\(entry.durationText) (\(entry.percentText))")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
            }
        }
    }
}
#endif
