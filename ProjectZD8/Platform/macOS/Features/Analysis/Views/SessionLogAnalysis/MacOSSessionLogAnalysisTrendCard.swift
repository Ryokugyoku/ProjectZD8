#if os(macOS)
import Charts
import SwiftUI
import ZD8Domain

/// macOS のセッション解析で選択 PID の時間変化を折れ線グラフとライブカーソル読み出しで示すカードです。
struct MacOSSessionLogAnalysisTrendCard: View {
    /// 選べる PID 系列です。
    let seriesList: [SessionPIDSeries]
    /// 折れ線グラフへ表示する PID の選択です。
    @Binding var selectedSeriesID: OBDPIDRequest?
    /// グラフ上でなぞって選択、または時刻ジャンプで指定した時刻です。
    @Binding var selectedDate: Date?
    /// 環境のロケールです。
    @Environment(\.locale) private var locale
    /// 選択時刻から最近傍観測点を二分探索で求める純粋解決器です。
    private let cursorResolver = SessionPIDTrendCursorResolver()

    /// 選択 PID の折れ線グラフ、または系列が無い時の案内を表示します。
    ///
    /// 責務: 選択中または先頭の PID 系列を、選択メニュー・読解ガイド・ライブ読み出し・折れ線グラフへ変換します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        if let series = selectedSeries {
            let cursor = cursorResolver.resolve(at: selectedDate, in: series)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                header(series: series, cursor: cursor, formatter: formatter)
                pidPicker(formatter: formatter)
                trendGuide(series, formatter: formatter)
                trendChart(series, cursor: cursor)
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        } else {
            ContentUnavailableView(
                "analysis.trend.empty.title",
                systemImage: "chart.xyaxis.line",
                description: Text("analysis.trend.empty.body")
            )
            .frame(maxWidth: .infinity, minHeight: MacOSRouteAnalysisMetrics.singleChartMinHeight)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        }
    }

    /// 現在選択中または先頭の折れ線系列です。
    private var selectedSeries: SessionPIDSeries? {
        seriesList.first(where: { $0.id == selectedSeriesID }) ?? seriesList.first
    }

    /// 見出し・説明とカーソル選択値のライブ読み出しを並べたヘッダー行です。
    ///
    /// 責務: タイトル領域と現在のカーソル読み出しバッジを左右に配置します。
    private func header(
        series: SessionPIDSeries,
        cursor: SessionPIDTrendCursorResolver.Cursor?,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.trend.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("analysis.trend.subtitle")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            cursorBadge(series: series, cursor: cursor, formatter: formatter)
        }
    }

    /// カーソル位置の時刻・数値、またはなぞり操作の案内バッジです。
    ///
    /// 責務: カーソル選択中は時刻と等幅数値を表示し、未選択時は操作ヒントを表示します。
    @ViewBuilder
    private func cursorBadge(
        series: SessionPIDSeries,
        cursor: SessionPIDTrendCursorResolver.Cursor?,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        if let cursor {
            let readoutFormatter = RouteAnalysisCursorReadoutFormatter(locale: locale)
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: readoutFormatter.timeText(for: cursor.observedAt))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: "|")
                    .foregroundStyle(DesignColorTokens.textTertiary)
                Text(verbatim: formatter.measurementText(cursor.value, unit: series.unit))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.xs)
            .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
            .accessibilityIdentifier("macos-analysis-trend-cursor-readout")
        } else {
            Text("analysis.trend.cursor.hint")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, DesignSpacingTokens.xs)
        }
    }

    /// 表示 PID を切り替えるピッカーです。
    ///
    /// 責務: 取得済み PID 系列の一覧から表示対象を切り替える選択メニューを構成し、ユーザー手動変更時のみカーソル時刻をリセットします。
    private func pidPicker(formatter: SessionLogAnalysisTextFormatter) -> some View {
        let selection = Binding<OBDPIDRequest?>(
            get: { selectedSeriesID },
            set: { newValue in
                guard selectedSeriesID != newValue else { return }
                selectedSeriesID = newValue
                selectedDate = nil
            }
        )
        return Picker("analysis.trend.pid", selection: selection) {
            ForEach(seriesList) { item in
                Text(verbatim: formatter.seriesName(item)).tag(Optional(item.id))
            }
        }
        .accessibilityIdentifier("macos-analysis-trend-pid-picker")
    }

    /// 選択 PID の識別子・意味・最小/平均/最大統計を表示します。
    ///
    /// 責務: PID ラベル・車種バッジ・解釈説明・統計値をグループカードにまとめます。
    private func trendGuide(_ series: SessionPIDSeries, formatter: SessionLogAnalysisTextFormatter) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: formatter.pidLabel(service: series.id.service, pid: series.id.pid, header: series.id.header))
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                if let modelCode = series.vehicleModelCode {
                    VehicleModelBadge(modelCode: modelCode)
                }
            }
            Text(LocalizedStringKey(series.interpretationKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DesignSpacingTokens.xl) {
                statistic("analysis.trend.minimum", value: series.minimumValue, unit: series.unit, formatter: formatter)
                statistic("analysis.trend.average", value: series.averageValue, unit: series.unit, formatter: formatter)
                statistic("analysis.trend.maximum", value: series.maximumValue, unit: series.unit, formatter: formatter)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
    }

    /// カーソル連動対応の折れ線グラフを描画します。
    ///
    /// 責務: 折れ線と選択カーソルの垂直線・強調点を描画し、X 軸なぞり操作を選択時刻へ接続します。
    private func trendChart(_ series: SessionPIDSeries, cursor: SessionPIDTrendCursorResolver.Cursor?) -> some View {
        let timeLabel = String(localized: "analysis.chart.time", locale: locale)
        let valueLabel = String(localized: "analysis.chart.value", locale: locale)
        return Chart {
            ForEach(series.points) { point in
                LineMark(
                    x: .value(timeLabel, point.observedAt),
                    y: .value(valueLabel, point.value)
                )
                .foregroundStyle(DesignColorTokens.accentCyan)
                .lineStyle(StrokeStyle(lineWidth: MacOSRouteAnalysisMetrics.chartLineWidth))
                .interpolationMethod(.linear)
            }
            if let cursor {
                RuleMark(x: .value(timeLabel, cursor.observedAt))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: MacOSRouteAnalysisMetrics.selectionRuleWidth, dash: [4, 3]))
                PointMark(
                    x: .value(timeLabel, cursor.observedAt),
                    y: .value(valueLabel, cursor.value)
                )
                .foregroundStyle(DesignColorTokens.accentCyan)
            }
        }
        .chartXSelection(value: $selectedDate)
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
        .chartYAxisLabel(series.unit)
        .frame(minHeight: MacOSRouteAnalysisMetrics.singleChartMinHeight)
    }

    /// 統計名と等幅数値を縦に並べて表示します。
    ///
    /// 責務: 1 項目の最小/平均/最大統計を見出し付きで表示します。
    private func statistic(
        _ key: LocalizedStringKey,
        value: Double,
        unit: String,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: formatter.measurementText(value, unit: unit))
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
    }
}
#endif
