#if os(iOS)
import Charts
import SwiftUI
import ZD8Domain

/// iPhone の車両コンディション・性能総括画面で過去セッション間の総合変化指標推移を描く Swift Charts カードです。
struct IOSVehicleConditionTrendChartCard: View {
    /// チャート描画用の純粋トレンドデータです。
    let chartData: VehicleConditionTrendChartData
    /// グラフ上で選択中のセッション日時です。
    @State private var selectedDate: Date?
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// トレンド見出し・待機案内または折れ線グラフ＋凡例を描画します。
    ///
    /// 責務: 参照不足時点を 0 埋めせずに除外し、閾値超過ピーク点のみをオレンジで強調表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.cardSpacing) {
            Text("analysis.condition.chart.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            if chartData.hasComparablePoints {
                selectedPointReadout
                trendChart
                legendRow
            } else {
                Text(LocalizedStringKey(chartData.emptyMessageKey ?? "analysis.condition.chart.empty_comparable"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
        .accessibilityIdentifier("ios-vehicle-condition-trend-chart")
    }

    /// 選択中プロット点の時刻・変化スコア・ピーク系統・中断注記を表示します。
    @ViewBuilder
    private var selectedPointReadout: some View {
        if let point = selectedPoint, let score = point.overallChangeScore {
            let isPeak = score >= chartData.deviationThreshold
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(point.startedAt, format: Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: "|")
                    .foregroundStyle(DesignColorTokens.separator)
                Text(score.formatted(.number.precision(.fractionLength(2)).locale(locale)))
                    .foregroundStyle(isPeak ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan)
                if let peakSystem = point.peakSystem {
                    Text(LocalizedStringKey(peakSystem.titleKey))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                }
                if point.isInterrupted {
                    DesignStatusCapsuleBadge(
                        titleKey: "analysis.condition.chart.interrupted_badge",
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(
                            IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity
                        )
                    )
                }
            }
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                DesignColorTokens.backgroundSecondary,
                in: DesignRadiusTokens.shape(IOSVehicleConditionSummaryMetrics.tileCornerRadius)
            )
        }
    }

    /// Swift Charts による横断トレンド折れ線＋閾値ライン＋ピーク点です。
    private var trendChart: some View {
        let comparablePoints = chartData.points.filter { $0.overallChangeScore != nil }
        let xLabel = VehicleConditionLocalizedMessage(key: "analysis.condition.chart.x_axis").resolve(locale: locale)
        let yLabel = VehicleConditionLocalizedMessage(key: "analysis.condition.chart.y_axis").resolve(locale: locale)
        return Chart {
            RuleMark(y: .value(yLabel, chartData.deviationThreshold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .lineStyle(StrokeStyle(lineWidth: IOSVehicleConditionSummaryMetrics.thresholdRuleWidth, dash: [5, 4]))

            ForEach(comparablePoints) { point in
                if let score = point.overallChangeScore {
                    LineMark(
                        x: .value(xLabel, point.startedAt),
                        y: .value(yLabel, score)
                    )
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .lineStyle(StrokeStyle(lineWidth: IOSVehicleConditionSummaryMetrics.chartLineWidth))
                    .interpolationMethod(.linear)

                    PointMark(
                        x: .value(xLabel, point.startedAt),
                        y: .value(yLabel, score)
                    )
                    .foregroundStyle(
                        score >= chartData.deviationThreshold
                            ? DesignColorTokens.warningPeakOrange
                            : DesignColorTokens.accentCyan
                    )
                    .symbol(point.isInterrupted ? .diamond : .circle)
                }
            }

            if let selectedPoint, let score = selectedPoint.overallChangeScore {
                RuleMark(x: .value(xLabel, selectedPoint.startedAt))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: IOSVehicleConditionSummaryMetrics.thresholdRuleWidth))
                PointMark(
                    x: .value(xLabel, selectedPoint.startedAt),
                    y: .value(yLabel, score)
                )
                .foregroundStyle(
                    score >= chartData.deviationThreshold
                        ? DesignColorTokens.warningPeakOrange
                        : DesignColorTokens.accentCyan
                )
            }
        }
        .chartYScale(domain: chartData.yAxisDomain)
        .chartXSelection(value: $selectedDate)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(date, format: Date.FormatStyle(date: .numeric, time: .omitted, locale: locale))
                            .monospacedDigit()
                    }
                }
            }
        }
        .chartYAxisLabel(yLabel)
        .frame(height: IOSVehicleConditionSummaryMetrics.trendChartHeight)
    }

    /// 総合変化スコアと注目閾値の主要凡例行です。
    private var legendRow: some View {
        let primaryLegends = chartData.legendItems.filter { $0.tone != .neutral }
        return HStack(spacing: DesignSpacingTokens.md) {
            ForEach(primaryLegends) { item in
                Label {
                    Text(LocalizedStringKey(item.labelKey))
                } icon: {
                    Image(systemName: item.symbolName)
                        .foregroundStyle(legendColor(for: item.tone))
                }
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 選択時刻に最も近い比較済みプロット点です。
    private var selectedPoint: VehicleConditionTrendChartData.Point? {
        guard let selectedDate else { return nil }
        return chartData.points
            .filter { $0.overallChangeScore != nil }
            .min { lhs, rhs in
                abs(lhs.startedAt.timeIntervalSince(selectedDate)) < abs(rhs.startedAt.timeIntervalSince(selectedDate))
            }
    }

    /// 凡例トーンに対応するアクセント色を返します。
    private func legendColor(for tone: VehicleConditionTrendChartData.Tone) -> Color {
        switch tone {
        case .primaryAccent: DesignColorTokens.accentCyan
        case .attentionPeak: DesignColorTokens.warningPeakOrange
        case .neutral: DesignColorTokens.textSecondary
        }
    }
}
#endif
