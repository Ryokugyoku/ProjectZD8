#if os(iOS)
import Charts
import SwiftUI

/// iPhone の解析の「ルート」で、指標または標高の 1 段分の推移グラフを描画し、なぞった時刻を送出します。
struct IOSSessionLogAnalysisRouteChartPlot: View {
    /// グラフの見出しのローカライズキーです。
    let titleKey: String
    /// グラフの説明のローカライズキーです。
    let subtitleKey: String
    /// 描く系列です。
    let series: RouteAnalysisChartSeries
    /// 上下 2 段で共有する X 軸時刻範囲です。`nil` の場合は自動スケールを使います。
    let xDomain: ClosedRange<Date>?
    /// グラフの高さです。
    let height: CGFloat
    /// 折れ線の色です。
    let lineColor: Color
    /// 強調する時刻の範囲です。
    let highlightedTimeRanges: [ClosedRange<Date>]
    /// 選んでいる時刻です。選んでいない時は `nil` です。
    let selectedDate: Date?
    /// UI テストで使う識別子です。
    let accessibilityIdentifier: String
    /// なぞった時刻（離すと `nil`）を送出します。
    let onSelect: (Date?) -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 見出し・単位バッジ・説明・共通 X 軸および幅統一 Y 軸付きグラフを描画します。
    ///
    /// 責務: 強調の範囲・切れ目ごとの線・選んだ時刻の縦線を重ね、共通 X 軸と固定幅 Y 軸でプロット開始位置を揃えて描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.chartSpacing) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                if !series.unit.isEmpty {
                    Text(verbatim: series.unit)
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            Text(LocalizedStringKey(subtitleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            scaledChart
                .chartXSelection(value: selection)
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel {
                            if let numeric = value.as(Double.self) {
                                Text(numeric.formatted(.number.precision(.fractionLength(0...1)).locale(locale)))
                                    .monospacedDigit()
                                    .frame(width: IOSRouteAnalysisMetrics.yAxisLabelWidth, alignment: .trailing)
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(date, format: Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .frame(height: height)
                .accessibilityIdentifier(accessibilityIdentifier)
        }
    }

    /// 共通 X 軸ドメインを条件付きで適用したグラフです。
    @ViewBuilder
    private var scaledChart: some View {
        if let xDomain {
            chart.chartXScale(domain: xDomain)
        } else {
            chart
        }
    }

    /// 強調の範囲・線・選んだ時刻の縦線を重ねたグラフ本体です。
    private var chart: some View {
        let timeLabel = String(localized: "analysis.chart.time", locale: locale)
        let valueLabel = String(localized: "analysis.chart.value", locale: locale)
        return Chart {
            ForEach(Array(highlightedTimeRanges.enumerated()), id: \.offset) { _, range in
                RectangleMark(xStart: .value(timeLabel, range.lowerBound), xEnd: .value(timeLabel, range.upperBound))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange.opacity(IOSRouteAnalysisMetrics.highlightOpacity))
            }
            ForEach(series.points) { point in
                LineMark(
                    x: .value(timeLabel, point.date),
                    y: .value(valueLabel, point.value),
                    series: .value("line", point.lineID)
                )
                .foregroundStyle(lineColor)
                .lineStyle(StrokeStyle(lineWidth: IOSRouteAnalysisMetrics.chartLineWidth))
                .interpolationMethod(.linear)
            }
            if let selectedDate {
                RuleMark(x: .value(timeLabel, selectedDate))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: IOSRouteAnalysisMetrics.selectionRuleWidth))
            }
        }
    }

    /// グラフの選択と時刻の送出をつなぐ束縛です。
    private var selection: Binding<Date?> {
        Binding(get: { selectedDate }, set: { onSelect($0) })
    }
}
#endif
