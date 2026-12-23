#if os(iOS)
import Charts
import SwiftUI
import ZD8Domain

/// エンジン解析の「湿り空気密度補正 LTFT 切り分け」カードです。
struct IOSEngineAnalysisLTFTCard: View {
    /// LTFT セクションの純粋表示モデルです。
    let section: EngineAnalysisPresentation.LTFTSection
    /// チャート描画用の数値結果です。
    let ltftData: EngineCombustionAnalysisResult.LTFTAirDensityAnalysis
    /// ワークスペース操作の送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void
    /// `ⓘ` ボタン押下時のコールバックです。
    let onInspect: (AnalysisCalculationInspectorPresentation) -> Void

    /// チャート描画用の 1 項目です。
    private struct BarItem: Identifiable {
        /// 一意識別子です。
        let id: String
        /// ラベル用ローカライズキーです。
        let labelKey: String
        /// 表示値（%）です。
        let value: Double
        /// 棒グラフの色です。
        let color: Color
    }

    /// チャートへ渡す LTFT 内訳データ列です。
    private var chartItems: [BarItem] {
        var items: [BarItem] = []
        if let raw = ltftData.rawLTFTPercent, raw.isFinite {
            items.append(BarItem(id: "raw", labelKey: "analysis.engine.ltft.chart.raw", value: raw, color: DesignColorTokens.accentCyan))
        }
        if let weather = ltftData.weatherCorrectionPercent, weather.isFinite {
            items.append(
                BarItem(
                    id: "weather",
                    labelKey: "analysis.engine.ltft.chart.weather",
                    value: weather,
                    color: DesignColorTokens.connectedGreen
                )
            )
        }
        if let corrected = ltftData.correctedLTFTDeviationPercent, corrected.isFinite {
            items.append(
                BarItem(
                    id: "corrected",
                    labelKey: "analysis.engine.ltft.chart.corrected",
                    value: corrected,
                    color: tendencyColor
                )
            )
        }
        return items
    }

    /// 見出し・気象補正トグル・比較チャート・傾向詳細・指標タイルを描画します。
    ///
    /// 責務: 実測 LTFT と湿り空気密度補正成分・補正後偏位の比較を視覚化し、`ⓘ` 根拠導線を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            weatherCorrectionToggle
            if section.hasData {
                dataContent
            } else {
                DesignStatusNoticeRow(
                    systemImage: "waveform.path",
                    iconColor: DesignColorTokens.textSecondary,
                    titleKey: section.tendencyBadgeKey,
                    messageKey: section.tendencyDetailKey
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-engine-ltft-card")
    }

    /// カードタイトル・傾向バッジ・右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.engine.ltft_air_density.title")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: section.tendencyBadgeKey,
                    foregroundColor: tendencyColor,
                    backgroundColor: tendencyColor.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
                )
            }
            Spacer(minLength: 0)
            Button {
                onInspect(section.inspector)
            } label: {
                Image(systemName: "info.circle")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("analysis.inspector.title"))
        }
    }

    /// 湿り空気密度による気象補正の有効・無効トグルです。
    private var weatherCorrectionToggle: some View {
        Toggle(isOn: weatherCorrectionBinding) {
            Text("analysis.hub.filter.weather_correction")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .tint(DesignColorTokens.accentCyan)
    }

    /// 有効サンプル存在時のチャート・詳細文言・指標タイル群です。
    @ViewBuilder
    private var dataContent: some View {
        Text(LocalizedStringKey(section.tendencyDetailKey))
            .font(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)

        if !chartItems.isEmpty {
            ltftChart
        }
        metricTilesGrid
        sampleFooter
    }

    /// Swift Charts による実測 LTFT・気象補正・補正後偏位の比較棒グラフです。
    private var ltftChart: some View {
        Chart {
            RuleMark(y: .value("0 %", 0))
                .foregroundStyle(DesignColorTokens.separator)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

            ForEach(chartItems) { item in
                BarMark(
                    x: .value("Component", item.id),
                    y: .value("%", item.value)
                )
                .foregroundStyle(item.color)
                .cornerRadius(DesignRadiusTokens.sm)
            }
        }
        .chartXAxis {
            AxisMarks(values: chartItems.map(\.id)) { value in
                AxisValueLabel {
                    if let rawID = value.as(String.self),
                       let item = chartItems.first(where: { $0.id == rawID }) {
                        Text(LocalizedStringKey(item.labelKey))
                            .font(DesignTypographyTokens.caption)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(verbatim: "\(Int(number.rounded()))%")
                            .designNumericFont(DesignTypographyTokens.caption)
                    }
                }
            }
        }
        .frame(height: IOSAnalysisMetrics.chartHeight)
    }

    /// 2 カラムの主要数値タイル群です。
    private var metricTilesGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
            ],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(titleKey: "analysis.engine.ltft.raw", valueText: section.rawLTFTText ?? "--")
            DesignKeyValueMetricTile(titleKey: "analysis.engine.ltft.corrected", valueText: section.correctedLTFTText ?? "--")
            if let weather = section.weatherCorrectionText {
                DesignKeyValueMetricTile(titleKey: "analysis.engine.ltft.weather_component", valueText: weather)
            }
            if let density = section.airDensityText {
                DesignKeyValueMetricTile(titleKey: "analysis.engine.ltft.air_density", valueText: density)
            }
            if let bank1 = section.bank1LTFTText {
                DesignKeyValueMetricTile(titleKey: "analysis.engine.ltft.bank1", valueText: bank1)
            }
            if section.shouldShowBank2, let bank2 = section.bank2LTFTText {
                DesignKeyValueMetricTile(titleKey: "analysis.engine.ltft.bank2", valueText: bank2)
            }
        }
    }

    /// 気象補正適用・未適用サンプル数の注記行です。
    private var sampleFooter: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            DesignInlineReferenceRow(
                titleKey: "analysis.engine.ltft.corrected_samples",
                valueText: "\(section.weatherCorrectedSampleCount)"
            )
            Spacer(minLength: 0)
            if section.uncorrectedSampleCount > 0 {
                DesignInlineReferenceRow(
                    titleKey: "analysis.engine.ltft.uncorrected_samples",
                    valueText: "\(section.uncorrectedSampleCount)"
                )
            }
        }
    }

    /// 気象補正トグル用の双方向バインディングです。
    private var weatherCorrectionBinding: Binding<Bool> {
        Binding(
            get: { section.isWeatherCorrectionEnabled },
            set: { newValue in
                if newValue != section.isWeatherCorrectionEnabled {
                    send(.weatherCorrectionToggled(newValue))
                }
            }
        )
    }

    /// 客観的傾向区分に応じた強調色です。
    private var tendencyColor: Color {
        switch section.tendency {
        case .insufficientData: DesignColorTokens.textSecondary
        case .withinReferenceRange, .weatherDominated: DesignColorTokens.connectedGreen
        case .leanSideDeviation, .richSideDeviation: DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
