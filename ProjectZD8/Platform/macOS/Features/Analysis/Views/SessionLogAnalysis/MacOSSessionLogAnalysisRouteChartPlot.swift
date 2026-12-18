#if os(macOS)
import Charts
import SwiftUI

/// macOS の上下 2 段連動ルートチャートのうち 1 段分を描画する単一チャート部品です。
///
/// 共通の `xDomain` と統一幅の Y 軸ラベルを用いることで、上下チャートのカーソル縦線を垂直一致させます。
struct MacOSSessionLogAnalysisRouteChartPlot: View {
    /// グラフの見出しのローカライズキーです。
    let titleKey: String
    /// グラフの説明のローカライズキーです。
    let subtitleKey: String
    /// 描く系列です。
    let series: RouteAnalysisChartSeries
    /// 上下チャートで共有する X 軸の時間範囲です。
    let xDomain: ClosedRange<Date>?
    /// 折れ線の色です。
    let lineColor: Color
    /// グラフの高さ（pt）です。
    let height: CGFloat
    /// 強調する時刻の範囲です。
    let highlightedTimeRanges: [ClosedRange<Date>]
    /// 選んでいる時刻です。選んでいない時は `nil` です。
    let selectedDate: Date?
    /// UI テストで使う識別子です。
    let accessibilityIdentifier: String
    /// なぞった時刻（離すと `nil`）を送出します。
    let onSelect: (Date?) -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 見出し・説明・連動チャートを描画します。
    ///
    /// 責務: 共通 X 軸ドメイン・強調範囲・切れ目ごとの折れ線・選択時刻縦線を描き、なぞった時刻を送出します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(subtitleKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
                if !series.unit.isEmpty {
                    Text(verbatim: series.unit)
                        .font(DesignTypographyTokens.caption.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }

            configuredChart
                .frame(height: height)
                .accessibilityIdentifier(accessibilityIdentifier)
        }
    }

    /// 共通 X 軸ドメインと Y 軸幅を適用したチャート本体です。
    @ViewBuilder
    private var configuredChart: some View {
        let base = baseChart
            .chartXSelection(value: selection)
            .chartYAxis {
                AxisMarks(position: .leading) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let number = value.as(Double.self) {
                            Text(number, format: .number.precision(.fractionLength(0...1)).locale(locale))
                                .designNumericFont(DesignTypographyTokens.caption)
                                .foregroundStyle(DesignColorTokens.textSecondary)
                                .frame(width: MacOSRouteAnalysisMetrics.linkedChartYAxisWidth, alignment: .trailing)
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

        if let xDomain {
            base.chartXScale(domain: xDomain)
        } else {
            base
        }
    }

    /// 強調範囲・折れ線・カーソル縦線を重ねた基本チャートです。
    private var baseChart: some View {
        let timeLabel = String(localized: "analysis.chart.time", locale: locale)
        let valueLabel = String(localized: "analysis.chart.value", locale: locale)
        return Chart {
            ForEach(Array(highlightedTimeRanges.enumerated()), id: \.offset) { _, range in
                RectangleMark(xStart: .value(timeLabel, range.lowerBound), xEnd: .value(timeLabel, range.upperBound))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange.opacity(MacOSRouteAnalysisMetrics.highlightOpacity))
            }
            ForEach(series.points) { point in
                LineMark(
                    x: .value(timeLabel, point.date),
                    y: .value(valueLabel, point.value),
                    series: .value("line", point.lineID)
                )
                .foregroundStyle(lineColor)
                .lineStyle(StrokeStyle(lineWidth: MacOSRouteAnalysisMetrics.chartLineWidth))
                .interpolationMethod(.linear)
            }
            if let selectedDate {
                RuleMark(x: .value(timeLabel, selectedDate))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: MacOSRouteAnalysisMetrics.selectionRuleWidth, dash: [4, 3]))
            }
        }
    }

    /// グラフの選択と時刻の送出をつなぐ Binding です。
    private var selection: Binding<Date?> {
        Binding(get: { selectedDate }, set: { onSelect($0) })
    }
}
#endif
