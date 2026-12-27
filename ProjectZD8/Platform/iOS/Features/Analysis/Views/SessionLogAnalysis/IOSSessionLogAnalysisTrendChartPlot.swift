#if os(iOS)
import Charts
import SwiftUI
import ZD8Domain

/// iPhone の単一セッション解析で 3 表現モード・未計測区間帯・クリップ済み同期カーソルを描画するチャート部品です。
struct IOSSessionLogAnalysisTrendChartPlot: View {
    /// 離散 2 値・多値 `state` ステップ描画用の結合済み水平区間モデルです。
    private struct BinaryBandInterval: Identifiable {
        /// 区間識別子です。
        let id: String
        /// 区間の開始時刻です。
        let start: Date
        /// 区間の終了時刻です。
        let end: Date
        /// 区間の元の状態値です。
        let rawValue: Double
        /// 矩形の下端値です。
        let lowerValue: Double
        /// 矩形の上端値です。
        let upperValue: Double
    }

    /// 描画対象の PID 系列です。
    let series: SessionPIDSeries
    /// 現在選択中の最近傍観測点カーソルです。
    let cursor: SessionPIDTrendCursorResolver.Cursor?
    /// チャート上で選択・なぞり操作した時刻です。
    @Binding var selectedDate: Date?
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 3 表現モードの Swift Charts と補助凡例を縦に配置します。
    ///
    /// 責務: 選択中の表現モードに応じたプロット領域をクリップ描画し、未計測区間・実測点の凡例を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            trendChart
            if !series.gapIntervals.isEmpty || series.renderMode == .sparseStepOrPoints {
                legendRow
            }
        }
    }

    /// プロット領域クリップ・単一点 X 軸保護・アクセシビリティを適用したチャート本体です。
    @ViewBuilder
    private var trendChart: some View {
        let configured = yConfiguredChart
            .frame(height: series.renderMode == .discreteBinaryBand ? IOSAnalysisMetrics.compactChartHeight : 240)
            .clipped()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilitySummary)
            .accessibilityIdentifier("ios-analysis-trend-chart")
        if let domain = resolvedXDomain() {
            configured.chartXScale(domain: domain)
        } else {
            configured
        }
    }

    /// 表現モードに応じた Y 軸設定を適用したチャートです。
    @ViewBuilder
    private var yConfiguredChart: some View {
        if isBinaryZeroOne {
            baseChart
                .chartYScale(domain: 0...1.15)
                .chartYAxis {
                    AxisMarks(position: .leading, values: [0, 1]) { value in
                        AxisGridLine()
                        AxisValueLabel {
                            if let numeric = value.as(Double.self) {
                                Text(verbatim: numeric >= 0.5 ? "ON" : "OFF")
                                    .designNumericFont(DesignTypographyTokens.caption)
                            }
                        }
                    }
                }
        } else {
            baseChart
                .chartYAxis {
                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                        AxisGridLine()
                        AxisTick()
                        AxisValueLabel {
                            if let numeric = value.as(Double.self) {
                                Text(numeric.formatted(.number.precision(.fractionLength(0...1)).locale(locale)))
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .chartYAxisLabel(series.unit)
        }
    }

    /// 共通の X 軸・選択操作・プロットクリップを備えたチャート骨格です。
    private var baseChart: some View {
        Chart {
            gapMarks
            modeMarks
            cursorMarks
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
        .chartPlotStyle { $0.clipped() }
    }

    /// 通信途絶などによる未計測区間を薄いグレー帯で描画します。
    @ChartContentBuilder
    private var gapMarks: some ChartContent {
        let timeLabel = timeAxisLabel
        ForEach(Array(series.gapIntervals.enumerated()), id: \.offset) { _, interval in
            RectangleMark(
                xStart: .value(timeLabel, interval.lowerBound),
                xEnd: .value(timeLabel, interval.upperBound)
            )
            .foregroundStyle(DesignColorTokens.textTertiary.opacity(0.16))
        }
    }

    /// `series.renderMode` に応じた 3 表現モードのマークを切り替えます。
    @ChartContentBuilder
    private var modeMarks: some ChartContent {
        switch series.renderMode {
        case .continuousWaveformWithGapBreaks:
            continuousMarks
        case .discreteBinaryBand:
            discreteBandMarks
        case .sparseStepOrPoints:
            segmentedLineMarks(opacity: 0.28, lineWidth: 1.25, interpolation: .linear)
            sparseObservedPointMarks
        }
    }

    /// 連続計測セグメントの線形折れ線・孤立点・ノック遅角ピーク点を描画します。
    @ChartContentBuilder
    private var continuousMarks: some ChartContent {
        let timeLabel = timeAxisLabel
        let valueLabel = valueAxisLabel
        segmentedLineMarks(opacity: 1.0, lineWidth: IOSRouteAnalysisMetrics.chartLineWidth, interpolation: .linear)
        isolatedSinglePointMarks
        if let peakID = resolvedPeakPointID(),
           let peakPoint = effectiveSegments.flatMap(\.points).first(where: { $0.id == peakID }) {
            PointMark(x: .value(timeLabel, peakPoint.observedAt), y: .value(valueLabel, peakPoint.value))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .symbolSize(52)
        }
    }

    /// セグメント単位でギャップを跨がずに折れ線またはステップ線を描画します。
    ///
    /// 責務: 2 点以上のセグメントだけを `series` 分割して描き、欠測区間を跨ぐ偽補間直線を防ぎます。
    @ChartContentBuilder
    private func segmentedLineMarks(
        opacity: Double,
        lineWidth: CGFloat,
        interpolation: InterpolationMethod
    ) -> some ChartContent {
        let timeLabel = timeAxisLabel
        let valueLabel = valueAxisLabel
        ForEach(effectiveSegments) { segment in
            if segment.points.count >= 2 {
                ForEach(segment.points) { point in
                    LineMark(
                        x: .value(timeLabel, point.observedAt),
                        y: .value(valueLabel, plotNumericValue(point.value)),
                        series: .value("Segment", segment.id)
                    )
                    .foregroundStyle(DesignColorTokens.accentCyan.opacity(opacity))
                    .lineStyle(StrokeStyle(lineWidth: lineWidth))
                    .interpolationMethod(interpolation)
                }
            }
        }
    }

    /// ギャップで孤立した 1 点のみのセグメントを可視化する点マークです。
    @ChartContentBuilder
    private var isolatedSinglePointMarks: some ChartContent {
        let timeLabel = timeAxisLabel
        let valueLabel = valueAxisLabel
        ForEach(effectiveSegments) { segment in
            if segment.points.count == 1, let single = segment.points.first {
                PointMark(
                    x: .value(timeLabel, single.observedAt),
                    y: .value(valueLabel, plotNumericValue(single.value))
                )
                .foregroundStyle(DesignColorTokens.accentCyan)
                .symbolSize(30)
            }
        }
    }

    /// 離散状態フラグを斜め補間なしの水平矩形ステップ帯とステップ境界線で描画します。
    @ChartContentBuilder
    private var discreteBandMarks: some ChartContent {
        let timeLabel = timeAxisLabel
        let valueLabel = valueAxisLabel
        ForEach(binaryBandIntervals) { span in
            RectangleMark(
                xStart: .value(timeLabel, span.start),
                xEnd: .value(timeLabel, span.end),
                yStart: .value(valueLabel, span.lowerValue),
                yEnd: .value(valueLabel, span.upperValue)
            )
            .foregroundStyle(DesignColorTokens.accentCyan.opacity(0.22))
        }
        segmentedLineMarks(opacity: 1.0, lineWidth: IOSRouteAnalysisMetrics.chartLineWidth, interpolation: .stepEnd)
        isolatedSinglePointMarks
    }

    /// 低頻度・疎サンプリング系列の実測ドットを描画します（最高値ピークのみオレンジ強調）。
    @ChartContentBuilder
    private var sparseObservedPointMarks: some ChartContent {
        let timeLabel = timeAxisLabel
        let valueLabel = valueAxisLabel
        let peakID = resolvedPeakPointID()
        ForEach(effectiveSegments) { segment in
            ForEach(segment.points) { point in
                let isPeak = (point.id == peakID)
                PointMark(x: .value(timeLabel, point.observedAt), y: .value(valueLabel, point.value))
                    .foregroundStyle(isPeak ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan)
                    .symbolSize(isPeak ? 54 : 34)
            }
        }
    }

    /// 選択中カーソルの縦破線と強調ドットを描画します。
    @ChartContentBuilder
    private var cursorMarks: some ChartContent {
        if let cursor {
            let timeLabel = timeAxisLabel
            let valueLabel = valueAxisLabel
            RuleMark(x: .value(timeLabel, cursor.observedAt))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineStyle(StrokeStyle(lineWidth: IOSRouteAnalysisMetrics.selectionRuleWidth, dash: [4, 3]))
            PointMark(x: .value(timeLabel, cursor.observedAt), y: .value(valueLabel, plotNumericValue(cursor.value)))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .symbolSize(64)
        }
    }

    /// 未計測区間帯と実測点の補助凡例行です。
    private var legendRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            if !series.gapIntervals.isEmpty {
                HStack(spacing: DesignSpacingTokens.xs) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(DesignColorTokens.textTertiary.opacity(0.24))
                        .frame(width: 12, height: 8)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey("analysis.phase4.chart.unmeasured_gap"))
                }
            }
            if series.renderMode == .sparseStepOrPoints {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Circle()
                        .fill(DesignColorTokens.accentCyan)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                    Text(LocalizedStringKey("analysis.phase4.chart.observed_point"))
                }
            }
            Spacer(minLength: 0)
        }
        .font(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
    }

    /// `segments` 未指定の単体系列にも対応した有効セグメント一覧です。
    private var effectiveSegments: [SessionPIDSeriesSegment] {
        if !series.segments.isEmpty { return series.segments }
        return series.points.isEmpty ? [] : [SessionPIDSeriesSegment(id: 0, points: series.points)]
    }

    /// 離散モードが標準的な 0/1 の二値状態であるかを判定します。
    private var isBinaryZeroOne: Bool {
        series.renderMode == .discreteBinaryBand && series.minimumValue >= 0 && series.maximumValue <= 1
    }

    /// セグメント内の連続同一非ゼロ状態を結合した水平矩形ステップ区間列です。
    private var binaryBandIntervals: [BinaryBandInterval] {
        var intervals: [BinaryBandInterval] = []
        for segment in effectiveSegments where segment.points.count >= 2 {
            appendBinaryIntervals(in: segment, to: &intervals)
        }
        return intervals
    }

    /// 単一セグメント内の連続同一非ゼロ状態を結合して水平矩形区間へ追加します。
    ///
    /// 責務: 多値 `state` 遷移時に区間を正しく分割し、同一値の連続区間は 1 つの矩形へ結合します。
    private func appendBinaryIntervals(in segment: SessionPIDSeriesSegment, to intervals: inout [BinaryBandInterval]) {
        let baseCount = intervals.count
        for (point, next) in zip(segment.points, segment.points.dropFirst()) {
            let value = plotNumericValue(point.value)
            guard next.observedAt > point.observedAt, value != 0 else { continue }
            if intervals.count > baseCount, let last = intervals.last, last.end == point.observedAt, last.rawValue == value {
                intervals[intervals.count - 1] = BinaryBandInterval(
                    id: last.id, start: last.start, end: next.observedAt,
                    rawValue: value, lowerValue: min(0, value), upperValue: max(0, value)
                )
            } else {
                intervals.append(BinaryBandInterval(
                    id: "\(segment.id)-\(intervals.count)", start: point.observedAt, end: next.observedAt,
                    rawValue: value, lowerValue: min(0, value), upperValue: max(0, value)
                ))
            }
        }
    }

    /// X 軸の全体範囲を算出します（単一点時は前後 1 秒を確保します）。
    ///
    /// 責務: 単一点系列でもプロット X 軸の幅が潰れないよう有効な表示ドメインを返します。
    private func resolvedXDomain() -> ClosedRange<Date>? {
        let points = effectiveSegments.flatMap(\.points)
        guard let minDate = points.map(\.observedAt).min(),
              let maxDate = points.map(\.observedAt).max() else { return nil }
        return minDate < maxDate ? minDate...maxDate : minDate.addingTimeInterval(-1)...maxDate.addingTimeInterval(1)
    }

    /// ピーク強調（オレンジドット）対象となる観測点 ID を描画点列から解決します。
    ///
    /// 責務: 低頻度プロット最高値点または連続波形のノック遅角・学習ピーク点のみをオレンジ対象として選びます。
    private func resolvedPeakPointID() -> Int64? {
        let renderedPoints = effectiveSegments.flatMap(\.points)
        guard renderedPoints.count > 1, series.maximumValue > series.minimumValue else { return nil }
        if series.renderMode == .sparseStepOrPoints {
            guard let maxVal = renderedPoints.map(\.value).max() else { return nil }
            return renderedPoints.last(where: { $0.value == maxVal })?.id
        }
        let isKnockMetric =
            series.canonicalMetricKey == CanonicalMetricKey.knockRetard.rawValue
            || series.canonicalMetricKey == CanonicalMetricKey.knockCorrection.rawValue
        guard isKnockMetric else { return nil }
        return renderedPoints.filter { $0.value != 0 }.max(by: { abs($0.value) < abs($1.value) })?.id
    }

    /// 環境ロケール適用済みの X 軸ラベルです。
    private var timeAxisLabel: String {
        SessionLogAnalysisTextFormatter.resolvedBundle(for: locale)
            .localizedString(forKey: "analysis.chart.time", value: nil, table: nil)
    }

    /// 環境ロケール適用済みの Y 軸ラベルです。
    private var valueAxisLabel: String {
        SessionLogAnalysisTextFormatter.resolvedBundle(for: locale)
            .localizedString(forKey: "analysis.chart.value", value: nil, table: nil)
    }

    /// VoiceOver 向けの簡潔なチャート要約ラベルです。
    private var accessibilitySummary: Text {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        let bundle = SessionLogAnalysisTextFormatter.resolvedBundle(for: locale)
        let modeText = bundle.localizedString(forKey: Self.modeTitleKey(for: series.renderMode), value: nil, table: nil)
        return Text(verbatim: "\(formatter.seriesName(series)), \(modeText), n = \(series.totalPointCount)")
    }

    /// 描画モードに応じた Y 座標値へ正規化します。
    ///
    /// 責務: 二値 `state` モード時は 0/1 へ丸め、それ以外は元の実測値を返します。
    private func plotNumericValue(_ value: Double) -> Double {
        isBinaryZeroOne ? (value > 0 ? 1.0 : 0.0) : value
    }

    /// 表現モードに対応するローカライズキーを返します。
    ///
    /// 責務: `TrendChartRenderMode` を Phase 4 共通チャートモード見出しキーへ変換します。
    static func modeTitleKey(for renderMode: TrendChartRenderMode) -> String {
        switch renderMode {
        case .continuousWaveformWithGapBreaks: "analysis.phase4.chart.mode.continuous_gapped"
        case .discreteBinaryBand: "analysis.phase4.chart.mode.discrete_step_band"
        case .sparseStepOrPoints: "analysis.phase4.chart.mode.sparse_point_plot"
        }
    }

    /// 実測中央サンプリング間隔を環境ロケール準拠の表示文字列へ整形します。
    ///
    /// 責務: 秒数に応じて小数桁数を切り替え、1 分以上は時間単位表記を返します。
    static func formattedMedianGap(_ seconds: TimeInterval?, locale: Locale) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        if seconds < 10.0 {
            return "\(seconds.formatted(.number.precision(.fractionLength(2)).locale(locale))) s"
        }
        if seconds < 60.0 {
            return "\(seconds.formatted(.number.precision(.fractionLength(1)).locale(locale))) s"
        }
        return SessionLogAnalysisTextFormatter(locale: locale).durationText(seconds)
    }
}
#endif
