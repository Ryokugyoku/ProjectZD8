#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone のセッション解析で選択 PID の時間変化を 3 表現モードグラフとカーソル読み出しで示すカードです。
struct IOSSessionLogAnalysisTrendCard: View {
    /// 選べる PID 系列です。
    let seriesList: [SessionPIDSeries]
    /// 折れ線グラフへ表示する PID の選択です。
    @Binding var selectedSeriesID: OBDPIDRequest?
    /// チャート上で選択している時刻です。
    @Binding var selectedDate: Date?
    /// 外部へ算出根拠インスペクター表示を委譲する場合のコールバックです（`nil` 時はカード内シートを表示）。
    var onOpenInspector: ((DesignCalculationInspectorItem) -> Void)? = nil
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// カード内で提示する算出根拠インスペクター項目です。
    @State private var presentedInspectorItem: DesignCalculationInspectorItem?
    /// 選択時刻から最近傍観測点を求める解決器です。
    private let cursorResolver = SessionPIDTrendCursorResolver()

    /// 選択 PID の推移グラフ、または系列が無い時の案内を表示します。
    ///
    /// 責務: 選択中または先頭の PID 系列を、選択メニュー・モードバッジ・周期ピル・`ⓘ`・カーソル読み出し・3 表現チャートへ変換します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        Group {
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
        .sheet(item: $presentedInspectorItem) { item in
            DesignCalculationInspectorSheet(item: item)
        }
    }

    /// 推移カードの本体を構築します。
    ///
    /// 責務: ヘッダー・PID 選択メニュー・ガイド・カーソル読み出し・`IOSSessionLogAnalysisTrendChartPlot` を縦に配置します。
    private func cardContent(series: SessionPIDSeries, formatter: SessionLogAnalysisTextFormatter) -> some View {
        let cursor = cursorResolver.resolve(at: selectedDate, in: series)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow(series: series, formatter: formatter)
            Picker("analysis.trend.pid", selection: manualSeriesSelection) {
                ForEach(seriesList) { item in
                    Text(verbatim: formatter.seriesName(item)).tag(Optional(item.id))
                }
            }
            .tint(DesignColorTokens.accentCyan)
            trendGuide(series, formatter: formatter)
            cursorReadout(cursor: cursor, series: series, formatter: formatter)
            IOSSessionLogAnalysisTrendChartPlot(
                series: series,
                cursor: cursor,
                selectedDate: $selectedDate
            )
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// タイトル・説明・算出根拠 `ⓘ` ボタンの上段行です。
    ///
    /// 責務: カード見出し・補助説明と 44pt タップ領域の算出根拠インスペクターボタンを左右配置します。
    private func headerRow(series: SessionPIDSeries, formatter: SessionLogAnalysisTextFormatter) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.trend.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("analysis.trend.subtitle")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button {
                openInspector(for: series, formatter: formatter)
            } label: {
                Image(systemName: "info.circle")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(
                        minWidth: IOSAnalysisMetrics.inspectorButtonSize,
                        minHeight: IOSAnalysisMetrics.inspectorButtonSize
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.title")))
            .accessibilityIdentifier("ios-analysis-trend-inspector-button")
        }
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

    /// 選択 PID の識別子・表現モード・実測中央間隔ピル・統計値を表示します。
    ///
    /// 責務: 1 件の PID 系列を読解ガイド・モードバッジ・周期ピル・最小/平均/最大統計へ変換します。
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
                Spacer(minLength: 0)
                rateAndCountPill(for: series)
            }
            modeAndIntervalBadges(series)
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

    /// 表現モードバッジと実測中央間隔ピルを幅に応じて配置します（オレンジ不使用）。
    ///
    /// 責務: 狭幅や大きな文字サイズ時は縦積みへ折り返し、表現モードとサンプリング間隔を視認性高く表示します。
    private func modeAndIntervalBadges(_ series: SessionPIDSeries) -> some View {
        let modeBadge = DesignStatusCapsuleBadge(
            titleKey: IOSSessionLogAnalysisTrendChartPlot.modeTitleKey(for: series.renderMode),
            foregroundColor: DesignColorTokens.textSecondary,
            backgroundColor: DesignColorTokens.backgroundSecondary,
            horizontalPadding: DesignSpacingTokens.sm,
            verticalPadding: 3
        )
        let gapText = IOSSessionLogAnalysisTrendChartPlot.formattedMedianGap(series.medianGapSeconds, locale: locale)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignSpacingTokens.xs) {
                modeBadge
                if let gapText { medianGapPill(gapText) }
            }
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                modeBadge
                if let gapText { medianGapPill(gapText) }
            }
        }
    }

    /// 実効サンプリングレートとサンプル件数のシアン薄 tint ピルです。
    ///
    /// 責務: 計測レートと観測件数を等幅数字のシアン薄 tint カプセルで表示します。
    private func rateAndCountPill(for series: SessionPIDSeries) -> some View {
        Text(verbatim: rateAndCountText(for: series))
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 3)
            .background(DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity), in: Capsule())
    }

    /// 実測中央間隔を示すグレーピルです。
    ///
    /// 責務: `analysis.phase4.dynamic_section.stat.median_gap` 見出しと実測中央間隔をグレーカプセルで表示します。
    private func medianGapPill(_ gapText: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.phase4.dynamic_section.stat.median_gap"))
            Text(verbatim: gapText)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
        }
        .font(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, 3)
        .background(DesignColorTokens.backgroundSecondary, in: Capsule())
    }

    /// グラフ選択時刻のライブ読み出し行です。
    ///
    /// 責務: 選択中なら最近傍観測点の時刻と数値を等幅数字で示し、未選択時は操作ヒントを出します。
    private func cursorReadout(
        cursor: SessionPIDTrendCursorResolver.Cursor?,
        series: SessionPIDSeries,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        let boxShape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return Group {
            if let cursor {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(cursor.observedAt, format: Date.FormatStyle(date: .omitted, time: .standard, locale: locale))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(verbatim: "|").foregroundStyle(DesignColorTokens.separator)
                    Text(verbatim: formattedMeasurement(cursor.value, series: series, formatter: formatter))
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

    /// 統計名と値を縦に並べて表示します。
    ///
    /// 責務: 1 件の PID 統計値を折れ線ガイド内の短い等幅表示へ変換します。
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

    /// 選択 PID の描画モード・周期・統計値から算出根拠 `ⓘ` インスペクターを開きます。
    ///
    /// 責務: 外部コールバック優先でインスペクター項目を渡し、未指定時はカード内シートを表示します。
    private func openInspector(for series: SessionPIDSeries, formatter: SessionLogAnalysisTextFormatter) {
        let labelKey = series.nameKey ?? formatter.pidLabel(
            service: series.id.service,
            pid: series.id.pid,
            header: series.id.header
        )
        var thresholds: [DesignCalculationInspectorItem.ThresholdEntry] = [
            .init(label: "analysis.trend.minimum", valueText: formatter.measurementText(series.minimumValue, unit: series.unit)),
            .init(label: "analysis.trend.average", valueText: formatter.measurementText(series.averageValue, unit: series.unit)),
            .init(label: "analysis.trend.maximum", valueText: formatter.measurementText(series.maximumValue, unit: series.unit))
        ]
        if let gapText = IOSSessionLogAnalysisTrendChartPlot.formattedMedianGap(series.medianGapSeconds, locale: locale) {
            thresholds.append(.init(label: "analysis.phase4.chart.legend.median_gap", valueText: gapText))
        }
        if !series.gapIntervals.isEmpty {
            thresholds.append(.init(
                label: "analysis.phase4.chart.unmeasured_gap",
                valueText: series.gapIntervals.count.formatted(.number.locale(locale))
            ))
        }
        let item = DesignCalculationInspectorItem(
            id: "trend-\(series.id.formattedCode)",
            titleKey: series.nameKey ?? "analysis.trend.title",
            pidItems: [.init(id: series.id.formattedCode, hexCode: series.id.formattedCode, labelKey: labelKey)],
            extractionConditions: [IOSSessionLogAnalysisTrendChartPlot.modeTitleKey(for: series.renderMode)],
            referenceThresholds: thresholds,
            sampleCountText: "n = \(series.totalPointCount.formatted(.number.locale(locale)))",
            limitations: [series.interpretationKey]
        )
        if let onOpenInspector { onOpenInspector(item) } else { presentedInspectorItem = item }
    }

    /// 実効サンプリングレートとサンプル数の結合テキストを返します。
    ///
    /// 責務: 有限な実効 Hz が取得できた場合は `X.XX Hz · n = Y`、不能時は `n = Y` を返します。
    private func rateAndCountText(for series: SessionPIDSeries) -> String {
        let countText = "n = \(series.totalPointCount.formatted(.number.locale(locale)))"
        guard let hz = series.effectiveSampleRateHz, hz.isFinite, hz > 0 else { return countText }
        let digits = hz < 1.0 ? 2 : 1
        return "\(hz.formatted(.number.precision(.fractionLength(digits)).locale(locale))) Hz · \(countText)"
    }

    /// カーソル読み出し用の値文字列を整形します。
    ///
    /// 責務: 二値 `state` モード時は `ON (1)` / `OFF (0)`、それ以外は単位付き数値文字列を返します。
    private func formattedMeasurement(
        _ value: Double,
        series: SessionPIDSeries,
        formatter: SessionLogAnalysisTextFormatter
    ) -> String {
        if series.renderMode == .discreteBinaryBand, series.minimumValue >= 0, series.maximumValue <= 1 {
            return value > 0 ? "ON (1)" : "OFF (0)"
        }
        return formatter.measurementText(value, unit: series.unit)
    }
}
#endif
