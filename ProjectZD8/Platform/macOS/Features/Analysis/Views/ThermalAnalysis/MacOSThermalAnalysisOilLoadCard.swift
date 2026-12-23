#if os(macOS)
import Charts
import SwiftUI

/// macOS 熱マネジメント解析画面の「油温熱負荷指数＆帯別棒グラフ」カードです。
struct MacOSThermalAnalysisOilLoadCard: View {
    /// 油温帯別熱負荷セクションの純粋表示データです。
    let section: ThermalAnalysisPresentation.OilThermalLoadSection
    /// しきい値編集シートを開くコールバックです。
    let onEditThresholds: () -> Void
    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 累積熱負荷指数・最高/平均油温・Swift Charts 帯別棒グラフ・滞在時間を描画します。
    ///
    /// 責務: 通常帯/注意帯/高負荷帯の時間・比率・累積熱負荷指数と算出根拠 `ⓘ` を提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                kpiSummaryRow
                bandDistributionChart
                bandDurationGrid
                Text(verbatim: "n = \(section.sampleCount)")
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
        .accessibilityIdentifier("macos-thermal-oil-load-card")
    }

    /// タイトル・しきい値編集ボタン・右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.thermal.oil_heat_load.title"), systemImage: "flame")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            Spacer(minLength: 0)

            Button(action: onEditThresholds) {
                Label(LocalizedStringKey("analysis.thermal.threshold.action.edit"), systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if let inspector = section.inspector {
                inspectorButton(inspector: inspector)
            }
        }
    }

    /// 熱負荷指数および最高/平均油温サマリー行です。
    private var kpiSummaryRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: section.formattedHeatLoadValue)
                    .designNumericFont(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(heatLoadColor)
                Text(verbatim: section.heatLoadScaleText)
                    .designNumericFont(DesignTypographyTokens.kpiUnit)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), spacing: DesignSpacingTokens.sm)],
                spacing: DesignSpacingTokens.sm
            ) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.thermal.oil.max_temp",
                    valueText: section.maximumOilTemperatureText ?? "--"
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.thermal.oil.avg_temp",
                    valueText: section.averageOilTemperatureText ?? "--"
                )
            }
        }
    }

    /// 通常・注意・高負荷帯の滞在比率を描画する Swift Charts 棒グラフです。
    private var bandDistributionChart: some View {
        Chart(bandEntries) { entry in
            BarMark(
                x: .value("Ratio", entry.percentValue),
                y: .value("Band", entry.id)
            )
            .foregroundStyle(entry.color)
            .cornerRadius(DesignRadiusTokens.sm)
            .annotation(position: .trailing) {
                Text(verbatim: entry.percentText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .chartYAxis {
            AxisMarks(values: bandEntries.map(\.id)) { value in
                AxisValueLabel {
                    if let id = value.as(String.self),
                       let entry = bandEntries.first(where: { $0.id == id }) {
                        Text(LocalizedStringKey(entry.labelKey))
                            .font(DesignTypographyTokens.caption)
                    }
                }
            }
        }
        .chartXScale(domain: 0...100)
        .chartXAxisLabel("%")
        .frame(height: MacOSAnalysisMetrics.compactChartHeight)
    }

    /// 3 帯域の滞在時間・百分率タイル群です。
    private var bandDurationGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.oil.band.normal",
                valueText: "\(section.normalDurationText) (\(section.normalRatioPercentText))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.oil.band.warning",
                valueText: "\(section.warningDurationText) (\(section.warningRatioPercentText))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.oil.band.severe",
                valueText: "\(section.severeDurationText) (\(section.severeRatioPercentText))"
            )
        }
    }

    /// 右上 `ⓘ` 算出根拠ボタンです。
    private func inspectorButton(inspector: AnalysisCalculationInspectorPresentation) -> some View {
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
                item: MacOSAnalysisInspectorAdapter.makeItem(from: inspector, id: "thermal-oil-load"),
                onClose: { isInspectorPresented = false }
            )
        }
    }

    /// 帯別棒グラフの行データです。
    private var bandEntries: [OilBandBarEntry] {
        [
            OilBandBarEntry(
                id: "normal",
                labelKey: "analysis.thermal.oil.band.normal",
                percentValue: max(0, min(100, section.normalRatio * 100.0)),
                percentText: section.normalRatioPercentText,
                color: DesignColorTokens.accentCyan
            ),
            OilBandBarEntry(
                id: "warning",
                labelKey: "analysis.thermal.oil.band.warning",
                percentValue: max(0, min(100, section.warningRatio * 100.0)),
                percentText: section.warningRatioPercentText,
                color: DesignColorTokens.warningPeakOrange
            ),
            OilBandBarEntry(
                id: "severe",
                labelKey: "analysis.thermal.oil.band.severe",
                percentValue: max(0, min(100, section.severeRatio * 100.0)),
                percentText: section.severeRatioPercentText,
                color: DesignColorTokens.destructiveRed
            )
        ]
    }

    /// 熱負荷指数に応じた強調色です。
    private var heatLoadColor: Color {
        guard let index = section.cumulativeHeatLoadIndex else { return DesignColorTokens.textTertiary }
        if index >= 60 { return DesignColorTokens.destructiveRed }
        if index >= 25 { return DesignColorTokens.warningPeakOrange }
        return DesignColorTokens.accentCyan
    }
}

/// 油温帯別棒グラフ用の内部データモデルです。
private struct OilBandBarEntry: Identifiable {
    let id: String
    let labelKey: String
    let percentValue: Double
    let percentText: String
    let color: Color
}
#endif
