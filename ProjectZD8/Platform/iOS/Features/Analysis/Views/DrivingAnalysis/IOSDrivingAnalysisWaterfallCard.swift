#if os(iOS)
import Charts
import SwiftUI

/// 理論燃費（`MAF × λ`）の気象・勾配・冷間負荷ウォーターフォールチャートカードです。
struct IOSDrivingAnalysisWaterfallCard: View {
    /// ウォーターフォール棒グラフ描画用の区間モデルです。
    private struct WaterfallPlotItem: Identifiable {
        /// 区間の役割（基準/加算/減算）です。
        enum Role {
            case anchor
            case positive
            case negative
        }

        /// 一意識別子です。
        let id: DrivingAnalysisPresentation.WaterfallStep.Kind
        /// 段階名のローカライズキーです。
        let titleKey: String
        /// バー下端（km/L）です。
        let yStart: Double
        /// バー上端（km/L）です。
        let yEnd: Double
        /// 色分け種別です。
        let role: Role
    }

    /// 理論燃費ウォーターフォールセクションです。
    let section: DrivingAnalysisPresentation.FuelWaterfallSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// ベース/実測サマリー・ウォーターフォールチャート・未取得注記を描画します。
    ///
    /// 責務: 負荷要因別の km/L 差分を `BarMark(yStart:yEnd:)` で可視化し、仮定条件を明示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                summaryGrid
                waterfallChart
                stepsList
                noticesSection
            } else {
                Text(LocalizedStringKey("analysis.driving.fuel_waterfall.no_data"))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-driving-waterfall-card")
    }

    /// タイトルおよび算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.driving.fuel_waterfall.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            if section.inspector != nil {
                Button(action: onOpenInspector) {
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
            }
        }
    }

    /// ベース理論燃費・実測理論燃費・算出距離/消費燃料のグリッドです。
    private var summaryGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.fuel_waterfall.step.base",
                valueText: section.baseTheoreticalText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.fuel_waterfall.step.actual",
                valueText: section.actualTheoreticalText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.fuel_waterfall.distance",
                valueText: section.totalDistanceText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.fuel_waterfall.fuel",
                valueText: section.totalFuelText ?? "--"
            )
        }
    }

    /// `BarMark(yStart:yEnd:)` による理論燃費ウォーターフォールチャートです。
    private var waterfallChart: some View {
        let items = plotItems
        return Chart(items) { item in
            BarMark(
                x: .value("Step", item.id.rawValue),
                yStart: .value("Start", item.yStart),
                yEnd: .value("End", item.yEnd)
            )
            .foregroundStyle(color(for: item.role))
            .cornerRadius(DesignRadiusTokens.sm)
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let raw = value.as(String.self),
                       let item = items.first(where: { $0.id.rawValue == raw }) {
                        Text(LocalizedStringKey(item.titleKey))
                            .font(.caption2)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    .foregroundStyle(DesignColorTokens.separatorSubtle)
                AxisValueLabel {
                    if let kmPerL = value.as(Double.self) {
                        Text(verbatim: AnalysisMetricFormatter.fixedDecimal(kmPerL, fractionDigits: 1))
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textTertiary)
                    }
                }
            }
        }
        .frame(height: IOSAnalysisMetrics.chartHeight)
    }

    /// 各ステップの定量値一覧です。
    private var stepsList: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            ForEach(section.steps) { step in
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(LocalizedStringKey(step.titleKey))
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Spacer(minLength: 0)
                    Text(verbatim: step.formattedValueText)
                        .designNumericFont(DesignTypographyTokens.footnote.weight(.semibold))
                        .foregroundStyle(stepTextColor(step))
                }
            }
        }
    }

    /// 未取得・仮定条件に関する注記一覧です。
    @ViewBuilder
    private var noticesSection: some View {
        if !section.assumptionNoticeKeys.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                ForEach(section.assumptionNoticeKeys, id: \.self) { noticeKey in
                    HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                        Image(systemName: "info.circle")
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.warningPeakOrange)
                            .padding(.top, 2)
                            .accessibilityHidden(true)
                        Text(LocalizedStringKey(noticeKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(DesignSpacingTokens.sm)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        }
    }

    /// `WaterfallStep` 配列から累積棒グラフ区間を構築します。
    private var plotItems: [WaterfallPlotItem] {
        var running = 0.0
        var results: [WaterfallPlotItem] = []
        for step in section.steps {
            let item = makePlotItem(from: step, running: &running)
            results.append(item)
        }
        return results
    }

    /// 1 ステップ分のウォーターフォール区間を計算します。
    ///
    /// 責務: 基準・実測バーは 0 起点とし、負荷ステップは前段終点からの加減算区間として算出します。
    private func makePlotItem(
        from step: DrivingAnalysisPresentation.WaterfallStep,
        running: inout Double
    ) -> WaterfallPlotItem {
        switch step.id {
        case .base:
            let end = max(0.0, step.valueKmPerL)
            running = end
            return WaterfallPlotItem(id: step.id, titleKey: step.titleKey, yStart: 0.0, yEnd: end, role: .anchor)
        case .actual:
            let end = max(0.0, step.valueKmPerL)
            return WaterfallPlotItem(id: step.id, titleKey: step.titleKey, yStart: 0.0, yEnd: end, role: .anchor)
        case .gradeImpact, .weatherAeroImpact, .coldAndIdleImpact:
            let next = running + step.valueKmPerL
            let start = max(0.0, min(running, next))
            let end = max(0.0, max(running, next))
            let role: WaterfallPlotItem.Role = step.isPositiveOrNeutral ? .positive : .negative
            running = next
            return WaterfallPlotItem(id: step.id, titleKey: step.titleKey, yStart: start, yEnd: end, role: role)
        }
    }

    /// バー種別に対応する色を返します。
    ///
    /// 責務: 基準/実測はシアン、改善側はグリーン、負荷低下側はオレンジへ色分けします。
    private func color(for role: WaterfallPlotItem.Role) -> Color {
        switch role {
        case .anchor: DesignColorTokens.accentCyan
        case .positive: DesignColorTokens.connectedGreen
        case .negative: DesignColorTokens.warningPeakOrange
        }
    }

    /// ステップ明細行の文字色を返します。
    ///
    /// 責務: 基準/実測と差分の正負に応じて識別しやすい文字色を選択します。
    private func stepTextColor(_ step: DrivingAnalysisPresentation.WaterfallStep) -> Color {
        switch step.id {
        case .base, .actual: DesignColorTokens.textPrimary
        case .gradeImpact, .weatherAeroImpact, .coldAndIdleImpact:
            step.isPositiveOrNeutral ? DesignColorTokens.connectedGreen : DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
