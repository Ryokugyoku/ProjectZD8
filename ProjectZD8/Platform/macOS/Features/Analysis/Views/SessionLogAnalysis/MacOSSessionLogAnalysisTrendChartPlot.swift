#if os(macOS)
import Charts
import SwiftUI
import ZD8Domain

/// macOS の単一セッション推移チャートで 3 表現モード・未計測区間帯・周期ピルを描画するプロット部品です。
///
/// `SessionPIDSeries.renderMode` に応じて、適応ギャップ切断付きの連続波形・ON/OFF 矩形ステップ帯・低頻度実測点プロットを切り替えます。
struct MacOSSessionLogAnalysisTrendChartPlot: View {
    /// 離散状態帯の結合済み水平区間を表す内部描画モデルです。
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

    /// 表現モードバッジの表示属性です。
    private struct ModeAppearance {
        /// モード名ローカライズキーです。
        let titleKey: String
        /// SF Symbols アイコン名です。
        let symbolName: String
        /// 前景色です。
        let foregroundColor: Color
        /// 背景色です。
        let backgroundColor: Color
    }

    /// 描画対象の PID 系列です。
    let series: SessionPIDSeries
    /// 現在の選択時刻に対応する最近傍カーソルです。
    let cursor: SessionPIDTrendCursorResolver.Cursor?
    /// チャート上で選択された時刻です。
    @Binding var selectedDate: Date?
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// モードバッジ・周期ピル・3 表現モード Swift Charts・凡例を描画します。
    ///
    /// 責務: 表現モード情報とプロット領域を分離し、同期カーソル縦破線をプロット内のみへクリップして描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            metadataHeader
            configuredChart
            legendRow
        }
    }

    /// 狭幅時は 2 行へ折り返し、広幅時は 1 行へ並べる表現モードバッジと周期ピルのヘッダーです。
    private var metadataHeader: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignSpacingTokens.sm) {
                modeBadge
                detailPills
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                modeBadge
                detailPills
            }
        }
    }

    /// 微調整 6 に準拠したグレーまたはシアン薄 tint の表現モードバッジです。
    private var modeBadge: some View {
        let appearance = modeAppearance
        return DesignStatusCapsuleBadge(
            titleKey: appearance.titleKey,
            systemImage: appearance.symbolName,
            foregroundColor: appearance.foregroundColor,
            backgroundColor: appearance.backgroundColor,
            horizontalPadding: DesignSpacingTokens.sm,
            verticalPadding: 3
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    /// 中央間隔・実効サンプリングレート・観測数のピル列です。
    private var detailPills: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if let medianGapText = formattedMedianGap(series.medianGapSeconds) {
                metadataPill(titleKey: "analysis.phase4.dynamic_section.stat.median_gap", valueText: medianGapText)
            }
            if let rate = series.effectiveSampleRateHz, rate.isFinite {
                metadataPill(
                    titleKey: nil,
                    valueText: "\(rate.formatted(.number.precision(.fractionLength(2)).locale(locale))) Hz"
                )
            }
            metadataPill(
                titleKey: "analysis.phase4.dynamic_section.stat.samples",
                valueText: series.totalPointCount.formatted(.number.locale(locale))
            )
        }
    }

    /// 3 表現モードとプロット領域クリップを適用した Swift Charts 本体です。
    @ViewBuilder
    private var configuredChart: some View {
        if isBinaryZeroOne {
            xConfiguredChart.chartYScale(domain: 0...1.15)
        } else {
            xConfiguredChart
        }
    }

    /// X 軸ドメインおよび基本装飾を適用した Swift Charts です。
    @ViewBuilder
    private var xConfiguredChart: some View {
        let base = rawChart
            .chartXSelection(value: $selectedDate)
            .chartPlotStyle { $0.clipped() }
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
            .accessibilityIdentifier("macos-analysis-trend-chart-plot")
        if let domain = resolvedXDomain() {
            base.chartXScale(domain: domain)
        } else {
            base
        }
    }

    /// 未計測区間帯・表現モード別マーク・同期カーソルを重ねた基本チャートです。
    private var rawChart: some View {
        let bundle = SessionLogAnalysisTextFormatter.resolvedBundle(for: locale)
        let timeLabel = bundle.localizedString(forKey: "analysis.chart.time", value: nil, table: nil)
        let valueLabel = bundle.localizedString(forKey: "analysis.chart.value", value: nil, table: nil)
        return Chart {
            gapMarks(timeLabel: timeLabel)
            modeMarks(timeLabel: timeLabel, valueLabel: valueLabel)
            cursorMarks(timeLabel: timeLabel, valueLabel: valueLabel)
        }
    }

    /// 未計測区間（ギャップ）を薄いグレー帯として描画します。
    ///
    /// 責務: `gapIntervals` を視覚的な未計測帯として示し、十分な幅がある帯内にはラベルを表示します。
    @ChartContentBuilder
    private func gapMarks(timeLabel: String) -> some ChartContent {
        let totalSpan = series.points.last.flatMap { last in
            series.points.first.map { max(0, last.observedAt.timeIntervalSince($0.observedAt)) }
        } ?? 0
        ForEach(Array(series.gapIntervals.enumerated()), id: \.offset) { _, gap in
            RectangleMark(xStart: .value(timeLabel, gap.lowerBound), xEnd: .value(timeLabel, gap.upperBound))
                .foregroundStyle(DesignColorTokens.textSecondary.opacity(0.12))
                .annotation(position: .overlay, alignment: .top) {
                    if totalSpan > 0, gap.upperBound.timeIntervalSince(gap.lowerBound) / totalSpan >= 0.06 {
                        Text(LocalizedStringKey("analysis.phase4.chart.unmeasured_gap"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .lineLimit(1)
                            .padding(.top, DesignSpacingTokens.xs)
                    }
                }
        }
    }

    /// `renderMode` に応じて 3 種類のチャートマークを切り替えて描画します。
    ///
    /// 責務: 連続波形（ギャップ切断）・2 値 ON/OFF 帯・低頻度実測点プロットを排他的に選択します。
    @ChartContentBuilder
    private func modeMarks(timeLabel: String, valueLabel: String) -> some ChartContent {
        switch series.renderMode {
        case .continuousWaveformWithGapBreaks:
            continuousMarks(timeLabel: timeLabel, valueLabel: valueLabel)
        case .discreteBinaryBand:
            discreteBinaryMarks(timeLabel: timeLabel, valueLabel: valueLabel)
        case .sparseStepOrPoints:
            sparsePointMarks(timeLabel: timeLabel, valueLabel: valueLabel)
        }
    }

    /// 連続計測セグメントごとに線形折れ線（`.linear`）と該当ピーク点を描画します。
    ///
    /// 責務: セグメント単位の `series` 分割により通信途絶区間の偽補間直線を防ぎます。
    @ChartContentBuilder
    private func continuousMarks(timeLabel: String, valueLabel: String) -> some ChartContent {
        segmentedLineMarks(
            timeLabel: timeLabel,
            valueLabel: valueLabel,
            opacity: 1.0,
            lineWidth: MacOSRouteAnalysisMetrics.chartLineWidth,
            interpolation: .linear
        )
        isolatedSinglePointMarks(timeLabel: timeLabel, valueLabel: valueLabel)
        if let peakID = resolvedPeakPointID(),
           let peakPoint = effectiveSegments.flatMap(\.points).first(where: { $0.id == peakID }) {
            PointMark(x: .value(timeLabel, peakPoint.observedAt), y: .value(valueLabel, peakPoint.value))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .symbolSize(52)
        }
    }

    /// 離散状態（`state`）を斜め補間なしの水平矩形ステップ帯とステップ境界線で描画します。
    ///
    /// 責務: 0/1 および多値 `state` の非ゼロ滞在区間を矩形化し、1 点セグメントは `0` を含め点表示します。
    @ChartContentBuilder
    private func discreteBinaryMarks(timeLabel: String, valueLabel: String) -> some ChartContent {
        let layout = buildBinaryBandLayout()
        ForEach(layout.intervals) { band in
            RectangleMark(
                xStart: .value(timeLabel, band.start),
                xEnd: .value(timeLabel, band.end),
                yStart: .value(valueLabel, band.lowerValue),
                yEnd: .value(valueLabel, band.upperValue)
            )
            .foregroundStyle(DesignColorTokens.accentCyan.opacity(0.24))
        }
        segmentedLineMarks(
            timeLabel: timeLabel,
            valueLabel: valueLabel,
            opacity: 1.0,
            lineWidth: MacOSRouteAnalysisMetrics.chartLineWidth,
            interpolation: .stepEnd
        )
        ForEach(layout.isolatedPoints) { point in
            PointMark(x: .value(timeLabel, point.observedAt), y: .value(valueLabel, plotNumericValue(point.value)))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .symbolSize(34)
        }
    }

    /// 低頻度指標を実測 `PointMark` ドットと控えめ直線ガイドで描画します。
    ///
    /// 責務: スプライン補間を使わずに実測点を主役とし、最高値ドットのみをオレンジで強調します。
    @ChartContentBuilder
    private func sparsePointMarks(timeLabel: String, valueLabel: String) -> some ChartContent {
        let peakID = resolvedPeakPointID()
        segmentedLineMarks(timeLabel: timeLabel, valueLabel: valueLabel, opacity: 0.32, lineWidth: 1, interpolation: .linear)
        ForEach(effectiveSegments) { segment in
            ForEach(segment.points) { point in
                let isPeak = point.id == peakID
                PointMark(x: .value(timeLabel, point.observedAt), y: .value(valueLabel, point.value))
                    .foregroundStyle(isPeak ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan)
                    .symbolSize(isPeak ? 56 : 36)
            }
        }
    }

    /// セグメント単位に `series` 分割した折れ線またはステップ線を描画します。
    ///
    /// 責務: ギャップを跨ぐ偽補間直線を防ぎつつ線種・不透明度をモード別に切り替えます。
    @ChartContentBuilder
    private func segmentedLineMarks(
        timeLabel: String,
        valueLabel: String,
        opacity: Double,
        lineWidth: CGFloat,
        interpolation: InterpolationMethod
    ) -> some ChartContent {
        ForEach(effectiveSegments) { segment in
            if segment.points.count >= 2 {
                ForEach(segment.points) { point in
                    LineMark(
                        x: .value(timeLabel, point.observedAt),
                        y: .value(valueLabel, plotNumericValue(point.value)),
                        series: .value("segment", segment.id)
                    )
                    .foregroundStyle(DesignColorTokens.accentCyan.opacity(opacity))
                    .lineStyle(StrokeStyle(lineWidth: lineWidth))
                    .interpolationMethod(interpolation)
                }
            }
        }
    }

    /// 連続波形でギャップにより孤立した 1 点セグメントを点で補完します。
    ///
    /// 責務: 線が結べない単独観測点の不可視化を防ぎます。
    @ChartContentBuilder
    private func isolatedSinglePointMarks(timeLabel: String, valueLabel: String) -> some ChartContent {
        ForEach(effectiveSegments) { segment in
            if segment.points.count == 1, let single = segment.points.first {
                PointMark(x: .value(timeLabel, single.observedAt), y: .value(valueLabel, plotNumericValue(single.value)))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .symbolSize(30)
            }
        }
    }

    /// 選択カーソル位置の縦破線と強調点を描画します。
    ///
    /// 責務: 選択中時刻の垂直基準線と対応観測点をシアンで強調表示します。
    @ChartContentBuilder
    private func cursorMarks(timeLabel: String, valueLabel: String) -> some ChartContent {
        if let cursor {
            RuleMark(x: .value(timeLabel, cursor.observedAt))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineStyle(StrokeStyle(lineWidth: MacOSRouteAnalysisMetrics.selectionRuleWidth, dash: [4, 3]))
            PointMark(x: .value(timeLabel, cursor.observedAt), y: .value(valueLabel, plotNumericValue(cursor.value)))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .symbolSize(64)
        }
    }

    /// 必要な凡例項目（実測点・未計測区間）を 1 行で表示します。
    @ViewBuilder
    private var legendRow: some View {
        let showObserved = series.renderMode == .sparseStepOrPoints
        let showGap = !series.gapIntervals.isEmpty
        if showObserved || showGap {
            HStack(spacing: DesignSpacingTokens.lg) {
                if showObserved {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Circle().fill(DesignColorTokens.accentCyan).frame(width: 7, height: 7)
                        Text(LocalizedStringKey("analysis.phase4.chart.observed_point"))
                    }
                }
                if showGap {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(DesignColorTokens.textSecondary.opacity(0.22))
                            .frame(width: 12, height: 8)
                        Text(LocalizedStringKey("analysis.phase4.chart.unmeasured_gap"))
                    }
                }
            }
            .font(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 計測周期・実効レート・観測数のピルを表示します。
    ///
    /// 責務: 等幅数字を適用した控えめなグレー系ピルを統一レイアウトで生成します。
    private func metadataPill(titleKey: String?, valueText: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            if let titleKey {
                Text(LocalizedStringKey(titleKey))
            }
            Text(verbatim: valueText)
        }
        .designNumericFont(DesignTypographyTokens.caption.weight(.medium))
        .foregroundStyle(DesignColorTokens.textSecondary)
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, 3)
        .background(DesignColorTokens.textSecondary.opacity(0.10), in: Capsule())
    }

    /// セグメント配列が空の旧データでも描画できるようフォールバック済みのセグメント一覧を返します。
    private var effectiveSegments: [SessionPIDSeriesSegment] {
        if !series.segments.isEmpty { return series.segments }
        return series.points.isEmpty ? [] : [SessionPIDSeriesSegment(id: 0, points: series.points)]
    }

    /// 離散状態モードが 0/1 の標準二値かを判定します。
    private var isBinaryZeroOne: Bool {
        series.renderMode == .discreteBinaryBand && series.minimumValue >= 0 && series.maximumValue <= 1
    }

    /// 表現モードに応じた Y 座標値を返します（0/1 二値モード時は 0/1 に丸め）。
    ///
    /// 責務: 矩形帯・ステップ線・カーソル点の Y 座標基準を一致させます。
    private func plotNumericValue(_ value: Double) -> Double {
        isBinaryZeroOne ? (value > 0 ? 1.0 : 0.0) : value
    }

    /// 微調整 6 に準拠し、オレンジを排除したグレーまたはシアン薄 tint のモードバッジ属性を返します。
    private var modeAppearance: ModeAppearance {
        switch series.renderMode {
        case .continuousWaveformWithGapBreaks:
            ModeAppearance(
                titleKey: "analysis.phase4.chart.mode.continuous_gapped",
                symbolName: "waveform.path.ecg",
                foregroundColor: DesignColorTokens.accentCyan,
                backgroundColor: DesignColorTokens.accentCyan.opacity(0.12)
            )
        case .discreteBinaryBand:
            ModeAppearance(
                titleKey: "analysis.phase4.chart.mode.discrete_step_band",
                symbolName: "switch.2",
                foregroundColor: DesignColorTokens.accentCyan,
                backgroundColor: DesignColorTokens.accentCyan.opacity(0.12)
            )
        case .sparseStepOrPoints:
            ModeAppearance(
                titleKey: "analysis.phase4.chart.mode.sparse_point_plot",
                symbolName: "circle.dotted",
                foregroundColor: DesignColorTokens.textSecondary,
                backgroundColor: DesignColorTokens.textSecondary.opacity(0.12)
            )
        }
    }

    /// X 軸の全体範囲を算出します（単一点時は前後 1 秒を確保）。
    ///
    /// 責務: 点列先頭と末尾から有効な時間軸範囲を生成します。
    private func resolvedXDomain() -> ClosedRange<Date>? {
        guard let first = series.points.first?.observedAt,
              let last = series.points.last?.observedAt else { return nil }
        return first < last ? first...last : first.addingTimeInterval(-1)...last.addingTimeInterval(1)
    }

    /// ピーク強調（オレンジドット）対象となる観測点 ID を描画点列から解決します。
    ///
    /// 責務: 間引き後も含めた描画点列から、低頻度最高値点またはノック遅角ピーク点を確実に選択します。
    private func resolvedPeakPointID() -> Int64? {
        let renderedPoints = effectiveSegments.flatMap(\.points)
        guard renderedPoints.count > 1, series.maximumValue > series.minimumValue else {
            return nil
        }
        if series.renderMode == .sparseStepOrPoints {
            guard let maxVal = renderedPoints.map(\.value).max() else { return nil }
            return renderedPoints.last(where: { $0.value == maxVal })?.id
        }
        let isKnockMetric =
            series.canonicalMetricKey == CanonicalMetricKey.knockRetard.rawValue
            || series.canonicalMetricKey == CanonicalMetricKey.knockCorrection.rawValue
        if isKnockMetric {
            return renderedPoints.filter { $0.value != 0 }.max(by: { abs($0.value) < abs($1.value) })?.id
        }
        return nil
    }

    /// 実測中央サンプリング間隔を時間規模に応じた小数桁・時間単位へ整形します。
    ///
    /// 責務: 10 秒未満は小数 2 桁、1 分未満は小数 1 桁、1 分以上は分時表示を返します。
    private func formattedMedianGap(_ seconds: TimeInterval?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        if seconds < 10.0 {
            return "\(seconds.formatted(.number.precision(.fractionLength(2)).locale(locale))) s"
        }
        if seconds < 60.0 {
            return "\(seconds.formatted(.number.precision(.fractionLength(1)).locale(locale))) s"
        }
        return SessionLogAnalysisTextFormatter(locale: locale).durationText(seconds)
    }

    /// 各セグメントの 2 値・多値 `state` から水平矩形帯と 1 点セグメント点を構築します。
    ///
    /// 責務: 連続する同一非ゼロ状態を矩形結合し、単独点セグメントは `0` 値を含め点として残します。
    private func buildBinaryBandLayout() -> (intervals: [BinaryBandInterval], isolatedPoints: [SessionPIDSeries.Point]) {
        var intervals: [BinaryBandInterval] = []
        var isolatedPoints: [SessionPIDSeries.Point] = []
        for segment in effectiveSegments {
            if segment.points.count == 1, let single = segment.points.first {
                isolatedPoints.append(single)
                continue
            }
            appendBinaryIntervals(in: segment, to: &intervals)
        }
        return (intervals, isolatedPoints)
    }

    /// 単一セグメント内の連続同一非ゼロ状態を結合した水平矩形区間列を生成します。
    ///
    /// 責務: `1→2` などの多値遷移で区間を正しく分割し、同一値連続区間は 1 つの矩形へ結合します。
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
}
#endif
