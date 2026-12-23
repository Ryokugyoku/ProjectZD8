#if os(macOS)
import Charts
import SwiftUI

/// シビアコンディション 5 項目を Swift Charts 横棒グラフと詳細リストで定量分解表示するカードです。
struct MacOSDrivingAnalysisSevereConditionCard: View {
    /// シビアコンディション定量分解セクションデータです。
    let section: DrivingAnalysisPresentation.SevereConditionSection

    /// シビアコンディション分解カードを描画します。
    ///
    /// 責務: 総合高負荷比率・獲得標高・5 項目横棒グラフ・個別補足値を客観的比率として表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            summaryRow
            breakdownChart
            detailRowsList
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-severe-card")
    }

    /// 見出しと `ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("analysis.driving.severe.card_title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSDrivingAnalysisInspectorButton(
                inspector: section.inspector,
                id: "driving-severe"
            )
        }
    }

    /// 総合高負荷比率と累積獲得標高のサマリータイル行です。
    private var summaryRow: some View {
        HStack(spacing: MacOSAnalysisMetrics.gridSpacing) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.severe.composite_ratio",
                valueText: section.compositePercentText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.severe.elevation_gain",
                valueText: section.totalElevationGainText
            )
        }
    }

    /// Swift Charts 横棒 `BarMark` による 5 項目比率比較チャートです。
    private var breakdownChart: some View {
        Chart(section.items) { item in
            BarMark(
                x: .value(
                    LocalizedStringKey("analysis.driving.severe.axis.ratio"),
                    min(max((item.ratio ?? 0) * 100.0, 0), 100)
                ),
                y: .value(
                    LocalizedStringKey("analysis.driving.severe.axis.category"),
                    item.id.rawValue
                )
            )
            .foregroundStyle(barColor(for: item))
            .cornerRadius(DesignRadiusTokens.sm)
            .annotation(position: .trailing) {
                Text(verbatim: item.percentText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .chartXScale(domain: 0...100)
        .chartYAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let raw = value.as(String.self),
                       let item = section.items.first(where: { $0.id.rawValue == raw }) {
                        Text(LocalizedStringKey(item.titleKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textPrimary)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let num = value.as(Int.self) {
                        Text(verbatim: "\(num)%")
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        }
        .frame(height: MacOSAnalysisMetrics.compactChartHeight + 40)
        .accessibilityIdentifier("macos-driving-severe-chart")
    }

    /// 5 項目それぞれの比率と補助定量データの一覧です。
    private var detailRowsList: some View {
        VStack(spacing: 0) {
            ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider().overlay(DesignColorTokens.separatorSubtle)
                }
                detailRow(item)
            }
        }
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
    }

    /// 1 項目分の詳細定量行を構築します。
    ///
    /// 責務: 項目名・有効/未取得状態・補助定量情報（件数/時間/標高）・比率を整列表示します。
    private func detailRow(_ item: DrivingAnalysisPresentation.SevereConditionItem) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(item.titleKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.xs)
            if !item.isAvailable {
                Text(LocalizedStringKey("analysis.driving.severe.unavailable"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            } else if let detail = item.detailText {
                Text(verbatim: detail)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Text(verbatim: item.percentText)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(barColor(for: item))
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .accessibilityElement(children: .combine)
    }

    /// 比率に応じた棒グラフアクセント色を返します。
    private func barColor(for item: DrivingAnalysisPresentation.SevereConditionItem) -> Color {
        guard let ratio = item.ratio, item.isAvailable else {
            return DesignColorTokens.textTertiary.opacity(0.4)
        }
        return ratio >= 0.4 ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
    }
}
#endif
