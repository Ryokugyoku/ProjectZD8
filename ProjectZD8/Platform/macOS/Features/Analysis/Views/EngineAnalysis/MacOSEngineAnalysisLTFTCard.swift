#if os(macOS)
import Charts
import SwiftUI
import ZD8Domain

/// macOS エンジン解析画面の「湿り空気密度補正 LTFT」カードです。
struct MacOSEngineAnalysisLTFTCard: View {
    /// LTFT セクションの純粋表示データです。
    let section: EngineAnalysisPresentation.LTFTSection
    /// グラフ描画用の実測 LTFT 数値（%）です。
    let rawLTFTPercent: Double?
    /// グラフ描画用の気象理論補正成分（%）です。
    let weatherCorrectionPercent: Double?
    /// グラフ描画用の補正後 LTFT 偏位（%）です。
    let correctedLTFTDeviationPercent: Double?
    /// 湿り空気密度補正トグル変更コールバックです。
    let onToggleWeatherCorrection: (Bool) -> Void

    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 気象補正トグル・傾向バッジ・比較棒グラフ・メトリクスタイルを描画します。
    ///
    /// 責務: 実測 LTFT と気象要因理論補正成分・補正後偏位を切り分けて可視化します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            weatherCorrectionRow
            if section.hasData {
                tendencyRow
                if !chartEntries.isEmpty {
                    ltftComparisonChart
                }
                metricsGrid
                sampleBreakdownFooter
            } else {
                Text(LocalizedStringKey("analysis.engine.section.no_samples"))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(DesignSpacingTokens.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        DesignColorTokens.backgroundGrouped,
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    )
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-engine-ltft-card")
    }

    /// タイトル・傾向カプセル・右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.engine.ltft_air_density.title"), systemImage: "wind")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            DesignStatusCapsuleBadge(
                titleKey: section.tendencyBadgeKey,
                foregroundColor: tendencyColor,
                backgroundColor: tendencyColor.opacity(0.14)
            )

            Spacer(minLength: 0)

            inspectorButton
        }
    }

    /// 湿り空気密度による気象補正の有効・無効スイッチ行です。
    private var weatherCorrectionRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Toggle(isOn: weatherCorrectionBinding) {
                Text(LocalizedStringKey("analysis.hub.filter.weather_correction"))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(DesignColorTokens.accentCyan)

            Spacer(minLength: 0)

            if section.hasData {
                DesignStatusCapsuleBadge(
                    titleKey: section.isWeatherCorrected
                        ? "analysis.engine.ltft.correction_applied"
                        : "analysis.engine.ltft.correction_partial_or_off",
                    foregroundColor: section.isWeatherCorrected
                        ? DesignColorTokens.accentCyan
                        : DesignColorTokens.textSecondary,
                    backgroundColor: DesignColorTokens.backgroundGrouped
                )
            }
        }
    }

    /// 客観的傾向の詳細説明行です。
    private var tendencyRow: some View {
        Text(LocalizedStringKey(section.tendencyDetailKey))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 実測 LTFT・気象補正・補正後偏位を比較する Swift Charts 棒グラフです。
    private var ltftComparisonChart: some View {
        Chart(chartEntries) { entry in
            BarMark(
                x: .value("Component", entry.id),
                y: .value("Percent", entry.value)
            )
            .foregroundStyle(entry.color)
            .cornerRadius(DesignRadiusTokens.sm)
            .annotation(position: entry.value >= 0 ? .top : .bottom) {
                Text(verbatim: AnalysisMetricFormatter.signedPercentText(entry.value) ?? "--")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            RuleMark(y: .value("Baseline", 0))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(DesignColorTokens.separator)
        }
        .chartXAxis {
            AxisMarks(values: chartEntries.map(\.id)) { value in
                AxisValueLabel {
                    if let rawID = value.as(String.self),
                       let entry = chartEntries.first(where: { $0.id == rawID }) {
                        Text(LocalizedStringKey(entry.labelKey))
                            .font(DesignTypographyTokens.caption)
                    }
                }
            }
        }
        .chartYAxisLabel("%")
        .frame(height: MacOSAnalysisMetrics.compactChartHeight)
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 数値メトリクスを適応グリッド配置する補助タイル群です。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.ltft.metric.raw",
                valueText: section.rawLTFTText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.ltft.metric.weather_component",
                valueText: section.weatherCorrectionText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.ltft.metric.corrected_deviation",
                valueText: section.correctedLTFTText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.ltft.metric.air_density",
                valueText: section.airDensityText ?? "--"
            )
            if let bank1 = section.bank1LTFTText {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.engine.ltft.metric.bank1",
                    valueText: bank1
                )
            }
            if section.shouldShowBank2, let bank2 = section.bank2LTFTText {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.engine.ltft.metric.bank2",
                    valueText: bank2
                )
            }
        }
    }

    /// 気象補正適用済みサンプル数と未適用フォールバック件数の注記行です。
    private var sampleBreakdownFooter: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(verbatim: "n = \(section.weatherCorrectedSampleCount + section.uncorrectedSampleCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            if section.uncorrectedSampleCount > 0 {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey("analysis.engine.ltft.uncorrected_samples"))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                    Text(verbatim: "\(section.uncorrectedSampleCount)")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// 右上 `ⓘ` 算出根拠ボタンです。
    private var inspectorButton: some View {
        Button {
            isInspectorPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(
                    width: MacOSAnalysisMetrics.inspectorButtonSize,
                    height: MacOSAnalysisMetrics.inspectorButtonSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .popover(isPresented: $isInspectorPresented, arrowEdge: .trailing) {
            DesignCalculationInspectorPopover(
                item: MacOSAnalysisInspectorAdapter.makeItem(from: section.inspector, id: "engine-ltft"),
                onClose: { isInspectorPresented = false }
            )
        }
    }

    /// 棒グラフ用の比較データ列です。
    private var chartEntries: [LTFTBarEntry] {
        var entries: [LTFTBarEntry] = []
        if let raw = rawLTFTPercent, raw.isFinite {
            entries.append(
                LTFTBarEntry(
                    id: "raw",
                    labelKey: "analysis.engine.ltft.chart.raw",
                    value: raw,
                    color: DesignColorTokens.textSecondary
                )
            )
        }
        if let weather = weatherCorrectionPercent, weather.isFinite {
            entries.append(
                LTFTBarEntry(
                    id: "weather",
                    labelKey: "analysis.engine.ltft.chart.weather",
                    value: weather,
                    color: DesignColorTokens.accentCyan
                )
            )
        }
        if let corrected = correctedLTFTDeviationPercent, corrected.isFinite {
            entries.append(
                LTFTBarEntry(
                    id: "corrected",
                    labelKey: "analysis.engine.ltft.chart.corrected",
                    value: corrected,
                    color: tendencyColor
                )
            )
        }
        return entries
    }

    /// 気象補正トグル用の Binding です。
    private var weatherCorrectionBinding: Binding<Bool> {
        Binding(
            get: { section.isWeatherCorrectionEnabled },
            set: { newValue in
                guard newValue != section.isWeatherCorrectionEnabled else { return }
                onToggleWeatherCorrection(newValue)
            }
        )
    }

    /// 客観傾向に応じたアクセントカラーです。
    private var tendencyColor: Color {
        switch section.tendency {
        case .insufficientData: DesignColorTokens.textTertiary
        case .withinReferenceRange: DesignColorTokens.connectedGreen
        case .weatherDominated: DesignColorTokens.accentCyan
        case .leanSideDeviation, .richSideDeviation: DesignColorTokens.warningPeakOrange
        }
    }
}

/// LTFT 比較棒グラフ用の内部データ行です。
private struct LTFTBarEntry: Identifiable {
    let id: String
    let labelKey: String
    let value: Double
    let color: Color
}
#endif
