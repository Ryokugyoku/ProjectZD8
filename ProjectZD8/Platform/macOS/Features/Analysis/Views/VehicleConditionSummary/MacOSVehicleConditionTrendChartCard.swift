#if os(macOS)
import Charts
import SwiftUI

/// macOS 車両コンディション・性能総括画面のセッション横断トレンドチャートカードです。
///
/// 比較可能セッション時点の非隠蔽総合変化スコア推移をシアン基調で描画し、注目閾値超過ピークのみオレンジで強調します。
struct MacOSVehicleConditionTrendChartCard: View {
    /// 横断トレンドチャート用純粋データモデルです。
    let chartData: VehicleConditionTrendChartData
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// トレンドチャートカードを描画します。
    ///
    /// 責務: 比較可能点がある場合は Swift Charts グラフと凡例を描画し、不足時は 0 埋めせず待機案内を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if chartData.hasComparablePoints {
                trendChart
                interruptedLegendNote
            } else {
                emptyChartPlaceholder
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSVehicleConditionSummaryMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-vehicle-condition-trend-chart-card")
    }

    /// チャート見出しと凡例チップの行です。
    private var headerRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("analysis.condition.chart.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            HStack(spacing: DesignSpacingTokens.md) {
                ForEach(chartData.legendItems.prefix(2)) { item in
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Image(systemName: item.symbolName)
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(color(for: item.tone))
                            .accessibilityHidden(true)
                        Text(LocalizedStringKey(item.labelKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        }
    }

    /// Swift Charts によるセッション横断推移グラフです。
    private var trendChart: some View {
        let comparablePoints = chartData.points.compactMap { point -> (Point: VehicleConditionTrendChartData.Point, Score: Double)? in
            guard let score = point.overallChangeScore, score.isFinite else { return nil }
            return (point, score)
        }
        let xAxisLabel = VehicleConditionLocalizedMessage(key: "analysis.condition.chart.x_axis").resolve(locale: locale)
        let yAxisLabel = VehicleConditionLocalizedMessage(key: "analysis.condition.chart.y_axis").resolve(locale: locale)

        return Chart {
            RuleMark(y: .value(yAxisLabel, chartData.deviationThreshold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange.opacity(0.75))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: MacOSVehicleConditionSummaryMetrics.thresholdDashPattern))

            ForEach(comparablePoints, id: \.Point.id) { item in
                LineMark(
                    x: .value(xAxisLabel, item.Point.startedAt),
                    y: .value(yAxisLabel, item.Score)
                )
                .foregroundStyle(DesignColorTokens.accentCyan)
                .lineStyle(StrokeStyle(lineWidth: MacOSVehicleConditionSummaryMetrics.trendChartLineWidth))
                .interpolationMethod(.linear)

                PointMark(
                    x: .value(xAxisLabel, item.Point.startedAt),
                    y: .value(yAxisLabel, item.Score)
                )
                .foregroundStyle(
                    item.Score >= chartData.deviationThreshold
                        ? DesignColorTokens.warningPeakOrange
                        : DesignColorTokens.accentCyan
                )
                .symbolSize(MacOSVehicleConditionSummaryMetrics.trendChartPointSymbolSize)
            }
        }
        .chartYScale(domain: chartData.yAxisDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date, format: .dateTime.month().day().locale(locale))
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(number, format: .number.precision(.fractionLength(1)).locale(locale))
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        }
        .frame(height: MacOSVehicleConditionSummaryMetrics.trendChartHeight)
        .accessibilityIdentifier("macos-vehicle-condition-trend-chart")
    }

    /// 中断終了セッションが含まれている場合の透明補足行です。
    @ViewBuilder
    private var interruptedLegendNote: some View {
        let interruptedCount = chartData.points.filter { $0.overallChangeScore != nil && $0.isInterrupted }.count
        if interruptedCount > 0 {
            HStack(spacing: DesignSpacingTokens.xs) {
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.condition.chart.interrupted_badge",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
                )
                Text(
                    verbatim: VehicleConditionLocalizedMessage(
                        key: "analysis.condition.notice.interrupted_included",
                        arguments: [.int(interruptedCount)]
                    ).resolve(locale: locale)
                )
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 比較可能時点が不足している場合の待機プレースホルダーです。
    private var emptyChartPlaceholder: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Image(systemName: "chart.xyaxis.line")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(chartData.emptyMessageKey ?? "analysis.condition.chart.empty_comparable"))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: MacOSVehicleConditionSummaryMetrics.trendChartHeight, alignment: .center)
        .padding(DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(MacOSVehicleConditionSummaryMetrics.groupedCornerRadius))
    }

    /// 配色ロールをデザインシステムカラーへ解決します。
    private func color(for tone: VehicleConditionTrendChartData.Tone) -> Color {
        switch tone {
        case .primaryAccent: DesignColorTokens.accentCyan
        case .attentionPeak: DesignColorTokens.warningPeakOrange
        case .neutral: DesignColorTokens.textSecondary
        }
    }
}
#endif
