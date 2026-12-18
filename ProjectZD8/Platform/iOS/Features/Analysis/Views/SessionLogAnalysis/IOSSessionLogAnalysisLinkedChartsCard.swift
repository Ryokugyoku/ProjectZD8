#if os(iOS)
import SwiftUI

/// iPhone の解析の「ルート」で、ライブカーソル読み出しと上下 2 段の連動タイムライングラフを描画するカードです。
struct IOSSessionLogAnalysisLinkedChartsCard: View {
    /// 上段に描く選択指標の系列です。
    let metricChart: RouteAnalysisChartSeries?
    /// 下段に描く標高の系列です。
    let elevationChart: RouteAnalysisChartSeries?
    /// 上段チャートで強調表示する規制区間の時刻範囲です。
    let highlightedTimeRanges: [ClosedRange<Date>]
    /// 現在選択されている時刻の読み出しです。
    let cursor: RouteAnalysisCursor?
    /// グラフ操作で時刻が選択（または解除）された時のコールバックです。
    let onTimeSelected: (Date?) -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// ライブカーソル読み出しと上下 2 段チャートを描画します。
    ///
    /// 責務: `RouteAnalysisLinkedChartLayout` で共通 X 軸ドメインを算出し、指標チャートと標高チャートの時刻カーソルを垂直一致させます。
    var body: some View {
        let layout = RouteAnalysisLinkedChartLayout(
            metricChart: metricChart,
            elevationChart: elevationChart
        )
        VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.cardSpacing) {
            cursorReadoutBox
            if let metricChart, layout.hasMetricChart {
                IOSSessionLogAnalysisRouteChartPlot(
                    titleKey: "analysis.route.chart.metric_title",
                    subtitleKey: metricChart.titleKey,
                    series: metricChart,
                    xDomain: layout.xDomain,
                    height: IOSRouteAnalysisMetrics.metricChartHeight,
                    lineColor: DesignColorTokens.accentCyan,
                    highlightedTimeRanges: highlightedTimeRanges,
                    selectedDate: cursor?.date,
                    accessibilityIdentifier: "ios-analysis-route-metric-chart",
                    onSelect: onTimeSelected
                )
            }
            if let elevationChart, layout.hasElevationChart {
                IOSSessionLogAnalysisRouteChartPlot(
                    titleKey: elevationChart.titleKey,
                    subtitleKey: "analysis.route.elevation.subtitle",
                    series: elevationChart,
                    xDomain: layout.xDomain,
                    height: IOSRouteAnalysisMetrics.elevationChartHeight,
                    lineColor: DesignColorTokens.warningPeakOrange,
                    highlightedTimeRanges: [],
                    selectedDate: cursor?.date,
                    accessibilityIdentifier: "ios-analysis-route-elevation-chart",
                    onSelect: onTimeSelected
                )
            } else {
                Label("analysis.route.elevation.unavailable", systemImage: "mountain.2")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 上部に配置するライブカーソル読み出し枠です。
    private var cursorReadoutBox: some View {
        let boxShape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return Group {
            if let cursor {
                cursorDetails(cursor)
            } else {
                Text("analysis.trend.cursor.hint")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundSecondary, in: boxShape)
    }

    /// 選択時刻・指標値・標高・位置未記録案内を並べた読み出し内容です。
    ///
    /// 責務: ロケール準拠の時刻フォーマットと等幅数字で現在カーソル位置のテレメトリ値を表示します。
    /// - Parameter cursor: 選択時刻の読み出し情報。
    /// - Returns: 読み出し表示 View。
    private func cursorDetails(_ cursor: RouteAnalysisCursor) -> some View {
        let formatter = RouteAnalysisCursorReadoutFormatter(locale: locale)
        return VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.noticeSpacing) {
            HStack(spacing: IOSRouteAnalysisMetrics.readoutSpacing) {
                Label(formatter.timeText(for: cursor.date), systemImage: "clock")
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let metricValueText = cursor.metricValueText {
                    Label(metricValueText, systemImage: "gauge.with.dots.needle.50percent")
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                if let elevationText = cursor.elevationText {
                    Label(elevationText, systemImage: "mountain.2")
                        .foregroundStyle(DesignColorTokens.warningPeakOrange)
                }
            }
            .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if let messageKey = formatter.positionMessageKey(for: cursor) {
                Text(LocalizedStringKey(messageKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
