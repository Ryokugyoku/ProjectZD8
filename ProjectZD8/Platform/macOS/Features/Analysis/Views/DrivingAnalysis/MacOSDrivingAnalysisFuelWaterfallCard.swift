#if os(macOS)
import Charts
import SwiftUI

/// 理論燃費（`MAF × λ`）の負荷分解ウォーターフォールチャートと未取得注記を表示するカードです。
struct MacOSDrivingAnalysisFuelWaterfallCard: View {
    /// 理論燃費ウォーターフォールセクションデータです。
    let section: DrivingAnalysisPresentation.FuelWaterfallSection

    /// ウォーターフォールチャートカードを描画します。
    ///
    /// 責務: 基準→勾配→気象/空力→冷間/アイドル→実測理論燃費の段階分解と仮定注記を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                summaryRow
                waterfallChart
                if !section.assumptionNoticeKeys.isEmpty {
                    noticesBlock
                }
            } else {
                emptyPlaceholder
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-waterfall-card")
    }

    /// 見出しと `ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("analysis.driving.fuel_waterfall.card_title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.sm)
            if let inspector = section.inspector {
                MacOSDrivingAnalysisInspectorButton(
                    inspector: inspector,
                    id: "driving-waterfall"
                )
            }
        }
    }

    /// ベース・実測理論燃費および算出距離・消費燃料のサマリー行です。
    private var summaryRow: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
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
                titleKey: "analysis.driving.fuel_waterfall.total_distance",
                valueText: section.totalDistanceText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.fuel_waterfall.total_fuel",
                valueText: section.totalFuelText ?? "--"
            )
        }
    }

    /// Swift Charts `BarMark(yStart:yEnd:)` によるウォーターフォールチャートです。
    private var waterfallChart: some View {
        let bars = buildWaterfallBars()
        return Chart(bars) { bar in
            BarMark(
                x: .value(LocalizedStringKey("analysis.driving.fuel_waterfall.axis.step"), bar.step.id.rawValue),
                yStart: .value(LocalizedStringKey("analysis.driving.fuel_waterfall.axis.km_per_l"), bar.yStart),
                yEnd: .value(LocalizedStringKey("analysis.driving.fuel_waterfall.axis.km_per_l"), bar.yEnd)
            )
            .foregroundStyle(barColor(for: bar.step))
            .cornerRadius(DesignRadiusTokens.sm)
            .annotation(position: .top) {
                Text(verbatim: bar.step.formattedValueText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let raw = value.as(String.self),
                       let step = section.steps.first(where: { $0.id.rawValue == raw }) {
                        Text(LocalizedStringKey(step.titleKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textPrimary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let kmPerL = value.as(Double.self) {
                        Text(verbatim: String(format: "%.1f", kmPerL))
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        }
        .frame(height: MacOSAnalysisMetrics.chartHeight)
        .accessibilityIdentifier("macos-driving-waterfall-chart")
    }

    /// λ 仮定や標高/気象不在に関する透明注記ブロックです。
    private var noticesBlock: some View {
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 有効データが存在しない場合の案内表示です。
    private var emptyPlaceholder: some View {
        Text(LocalizedStringKey("analysis.driving.fuel_waterfall.empty"))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 各ステップの `yStart` / `yEnd` を累積計算して棒グラフエントリ配列を構築します。
    ///
    /// 責務: 絶対値ステップ（基準/実測）と差分ステップの開始・終了高さを決定します。
    private func buildWaterfallBars() -> [WaterfallBarEntry] {
        var running = 0.0
        return section.steps.map { step in
            let safeValue = step.valueKmPerL.isFinite ? step.valueKmPerL : 0.0
            switch step.id {
            case .base:
                running = max(0, safeValue)
                return WaterfallBarEntry(step: step, yStart: 0, yEnd: running)
            case .gradeImpact, .weatherAeroImpact, .coldAndIdleImpact:
                let next = max(0, running + safeValue)
                let entry = WaterfallBarEntry(
                    step: step,
                    yStart: min(running, next),
                    yEnd: max(running, next)
                )
                running = next
                return entry
            case .actual:
                return WaterfallBarEntry(step: step, yStart: 0, yEnd: max(0, safeValue))
            }
        }
    }

    /// ステップ種別および増減方向に応じた棒の配色を返します。
    private func barColor(for step: DrivingAnalysisPresentation.WaterfallStep) -> Color {
        switch step.id {
        case .base, .actual:
            DesignColorTokens.accentCyan
        case .gradeImpact, .weatherAeroImpact, .coldAndIdleImpact:
            step.isPositiveOrNeutral ? DesignColorTokens.connectedGreen : DesignColorTokens.warningPeakOrange
        }
    }
}

/// ウォーターフォール棒グラフ描画用の内部座標エントリです。
private struct WaterfallBarEntry: Identifiable {
    /// ステップ定義です。
    let step: DrivingAnalysisPresentation.WaterfallStep
    /// 棒の下端値（km/L）です。
    let yStart: Double
    /// 棒の上端値（km/L）です。
    let yEnd: Double

    /// `Identifiable` 用識別子です。
    var id: DrivingAnalysisPresentation.WaterfallStep.Kind { step.id }
}
#endif
