#if os(macOS)
import SwiftUI

/// macOS の解析の「ルート」表示で、共通 X 軸ドメイン・統一 Y 軸幅の上下 2 段連動チャートとライブカーソル読み出しを描画します。
struct MacOSSessionLogAnalysisLinkedChartsCard: View {
    /// 上段に描画する指標チャート系列です。
    let metricChart: RouteAnalysisChartSeries?
    /// 下段に描画する標高チャート系列です。
    let elevationChart: RouteAnalysisChartSeries?
    /// 強調する時刻の範囲です。
    let highlightedTimeRanges: [ClosedRange<Date>]
    /// 現在グラフ上で選択中のカーソル情報です。
    let cursor: RouteAnalysisCursor?
    /// グラフでなぞった時刻を送出します。
    let onSelectDate: (Date?) -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 上下 2 段連動チャートカードを描画します。
    ///
    /// 責務: `RouteAnalysisLinkedChartLayout` から算出した共通 X 軸範囲で上下チャートを同期し、上部にライブ読み出しを配置します。
    var body: some View {
        let layout = RouteAnalysisLinkedChartLayout(metricChart: metricChart, elevationChart: elevationChart)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            header
            if let metricChart, layout.hasMetricChart {
                MacOSSessionLogAnalysisRouteChartPlot(
                    titleKey: "analysis.route.chart.metric_title",
                    subtitleKey: metricChart.titleKey,
                    series: metricChart,
                    xDomain: layout.xDomain,
                    lineColor: DesignColorTokens.accentCyan,
                    height: MacOSRouteAnalysisMetrics.metricChartHeight,
                    highlightedTimeRanges: highlightedTimeRanges,
                    selectedDate: cursor?.date,
                    accessibilityIdentifier: "macos-analysis-route-metric-chart",
                    onSelect: onSelectDate
                )
            }
            if let elevationChart, layout.hasElevationChart {
                MacOSSessionLogAnalysisRouteChartPlot(
                    titleKey: elevationChart.titleKey,
                    subtitleKey: "analysis.route.elevation.subtitle",
                    series: elevationChart,
                    xDomain: layout.xDomain,
                    lineColor: DesignColorTokens.warningPeakOrange,
                    height: MacOSRouteAnalysisMetrics.elevationChartHeight,
                    highlightedTimeRanges: [],
                    selectedDate: cursor?.date,
                    accessibilityIdentifier: "macos-analysis-route-elevation-chart",
                    onSelect: onSelectDate
                )
            } else {
                Label("analysis.route.elevation.unavailable", systemImage: "mountain.2")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// タイトルとライブカーソル読み出しバッジを並べたヘッダー行です。
    private var header: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            Text("analysis.trend.title")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.sm)
            readoutView
        }
    }

    /// 選択時刻・指標値・標高のライブ読み出し、または操作ヒントです。
    @ViewBuilder
    private var readoutView: some View {
        if let cursor {
            let formatter = RouteAnalysisCursorReadoutFormatter(locale: locale)
            HStack(spacing: DesignSpacingTokens.sm) {
                Label(formatter.timeText(for: cursor.date), systemImage: "clock")
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let metricValueText = cursor.metricValueText {
                    Text(verbatim: "|").foregroundStyle(DesignColorTokens.textTertiary)
                    Label(metricValueText, systemImage: "gauge.with.dots.needle.50percent")
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                if let elevationText = cursor.elevationText {
                    Text(verbatim: "|").foregroundStyle(DesignColorTokens.textTertiary)
                    Label(elevationText, systemImage: "mountain.2")
                        .foregroundStyle(DesignColorTokens.warningPeakOrange)
                }
                if let messageKey = formatter.positionMessageKey(for: cursor) {
                    Text(LocalizedStringKey(messageKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.xs)
            .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("macos-analysis-route-cursor-readout")
        } else {
            Text("analysis.trend.cursor.hint")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }
}
#endif
