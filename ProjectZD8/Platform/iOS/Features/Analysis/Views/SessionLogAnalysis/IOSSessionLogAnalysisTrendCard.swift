#if os(iOS)
import Charts
import SwiftUI
import ZD8Domain

/// iPhone のセッション解析で選択 PID の時間変化を折れ線グラフとカーソル読み出しで示すカードです。
struct IOSSessionLogAnalysisTrendCard: View {
    /// 選べる PID 系列です。
    let seriesList: [SessionPIDSeries]
    /// 折れ線グラフへ表示する PID の選択です。
    @Binding var selectedSeriesID: OBDPIDRequest?
    /// チャート上で選択している時刻です。
    @Binding var selectedDate: Date?
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 選択時刻から最近傍観測点を求める解決器です。
    private let cursorResolver = SessionPIDTrendCursorResolver()

    /// 選択 PID の折れ線グラフ、または系列が無い時の案内を表示します。
    ///
    /// 責務: 選択中または先頭の PID 系列を、選択メニュー・読解ガイド・ライブカーソル読み出し・折れ線グラフのカードへ変換します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        if let series = selectedSeries {
            cardContent(series: series, formatter: formatter)
        } else {
            ContentUnavailableView(
                "analysis.trend.empty.title",
                systemImage: "chart.xyaxis.line",
                description: Text("analysis.trend.empty.body")
            )
            .padding(DesignSpacingTokens.lg)
            .designSurface(.contentCard)
        }
    }

    /// 折れ線カードの本体を構築します。
    ///
    /// 責務: PID 選択メニュー・ガイド・カーソル読み出し・Swift Charts を縦に配置します。
    /// - Parameters:
    ///   - series: 選択中の PID 系列。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: 推移カードの View。
    private func cardContent(series: SessionPIDSeries, formatter: SessionLogAnalysisTextFormatter) -> some View {
        let cursor = cursorResolver.resolve(at: selectedDate, in: series)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("analysis.trend.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("analysis.trend.subtitle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Picker("analysis.trend.pid", selection: manualSeriesSelection) {
                ForEach(seriesList) { item in
                    Text(verbatim: formatter.seriesName(item)).tag(Optional(item.id))
                }
            }
            .tint(DesignColorTokens.accentCyan)
            trendGuide(series, formatter: formatter)
            cursorReadout(cursor: cursor, unit: series.unit, formatter: formatter)
            trendChart(series: series, cursor: cursor)
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// ユーザーによる PID ピッカーの手動変更時のみ選択時刻をリセットするバインディングです。
    private var manualSeriesSelection: Binding<OBDPIDRequest?> {
        Binding(
            get: { selectedSeriesID },
            set: { newValue in
                if selectedSeriesID != newValue {
                    selectedDate = nil
                }
                selectedSeriesID = newValue
            }
        )
    }

    /// 現在選択中または先頭の折れ線系列です。
    private var selectedSeries: SessionPIDSeries? {
        seriesList.first(where: { $0.id == selectedSeriesID }) ?? seriesList.first
    }

    /// 選択 PID の識別子、意味、統計値、解釈上の注意を表示します。
    ///
    /// 責務: 1 件の PID 系列を折れ線グラフの読解ガイドへ変換します。
    /// - Parameters:
    ///   - series: 説明する PID 系列。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: PID の来歴と統計範囲を示す案内表示。
    private func trendGuide(_ series: SessionPIDSeries, formatter: SessionLogAnalysisTextFormatter) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: formatter.pidLabel(service: series.id.service, pid: series.id.pid, header: series.id.header))
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                if let modelCode = series.vehicleModelCode {
                    VehicleModelBadge(modelCode: modelCode)
                        .scaleEffect(0.68)
                        .frame(width: 26, height: 26)
                }
            }
            Text(LocalizedStringKey(series.interpretationKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DesignSpacingTokens.lg) {
                statistic("analysis.trend.minimum", value: series.minimumValue, unit: series.unit, formatter: formatter)
                statistic("analysis.trend.average", value: series.averageValue, unit: series.unit, formatter: formatter)
                statistic("analysis.trend.maximum", value: series.maximumValue, unit: series.unit, formatter: formatter)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.accentCyan.opacity(0.08),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
        )
    }

    /// グラフ選択時刻のライブ読み出し行です。
    ///
    /// 責務: 選択中なら最近傍観測点の時刻と数値を等幅数字で示し、未選択時は操作ヒントを出します。
    /// - Parameters:
    ///   - cursor: 最近傍観測点のカーソル結果。
    ///   - unit: 指標の単位。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: ライブ読み出し表示 View。
    private func cursorReadout(
        cursor: SessionPIDTrendCursorResolver.Cursor?,
        unit: String,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        let boxShape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return Group {
            if let cursor {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(cursor.observedAt, format: Date.FormatStyle(date: .omitted, time: .standard, locale: locale))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text("|").foregroundStyle(DesignColorTokens.separator)
                    Text(verbatim: formatter.measurementText(cursor.value, unit: unit))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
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

    /// 折れ線グラフ本体を構築します。
    ///
    /// 責務: 折れ線・選択時刻の垂直線と点・環境ロケール付き軸ラベルを描画します。
    /// - Parameters:
    ///   - series: 描く PID 系列。
    ///   - cursor: 現在選択中のカーソル観測点。
    /// - Returns: Swift Charts のグラフ View。
    private func trendChart(
        series: SessionPIDSeries,
        cursor: SessionPIDTrendCursorResolver.Cursor?
    ) -> some View {
        let timeLabel = String(localized: "analysis.chart.time", locale: locale)
        let valueLabel = String(localized: "analysis.chart.value", locale: locale)
        return Chart {
            ForEach(series.points) { point in
                LineMark(
                    x: .value(timeLabel, point.observedAt),
                    y: .value(valueLabel, point.value)
                )
                .foregroundStyle(DesignColorTokens.accentCyan)
                .lineStyle(StrokeStyle(lineWidth: IOSRouteAnalysisMetrics.chartLineWidth))
                .interpolationMethod(.linear)
            }
            if let cursor {
                RuleMark(x: .value(timeLabel, cursor.observedAt))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: IOSRouteAnalysisMetrics.selectionRuleWidth))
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
        .frame(height: 240)
    }

    /// 統計名と値を縦に並べて表示します。
    ///
    /// 責務: 1 件の PID 統計値を折れ線ガイド内の短い等幅表示へ変換します。
    /// - Parameters:
    ///   - key: 最小・平均・最大の見出し。
    ///   - value: 表示する数値。
    ///   - unit: PID 定義の単位。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: 見出し付き統計値。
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
