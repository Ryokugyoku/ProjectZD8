#if os(iOS)
import Charts
import SwiftUI

/// シビアコンディション 5 項目の定量分解チャート＆詳細カードです。
struct IOSDrivingAnalysisSevereCard: View {
    /// シビアコンディション定量分解セクションです。
    let section: DrivingAnalysisPresentation.SevereConditionSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// 総合指標・累積獲得標高・Swift Charts 横棒グラフ・5 項目明細を描画します。
    ///
    /// 責務: 欠損項目を 0% に潰さず未取得明示しながら、シビアコンディション 5 観点を比較可能にします。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            summaryGrid
            if !availableItems.isEmpty {
                horizontalBarChart
            }
            itemsList
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-driving-severe-card")
    }

    /// タイトルおよび算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.driving.severe.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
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

    /// 総合高負荷比率と累積獲得標高の 2 列タイルです。
    private var summaryGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.severe.composite",
                valueText: section.compositePercentText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.severe.elevation_gain",
                valueText: section.totalElevationGainText
            )
        }
    }

    /// 有効項目のシビアコンディション比率を示す横棒グラフです。
    private var horizontalBarChart: some View {
        Chart(availableItems) { item in
            let percent = min(max((item.ratio ?? 0.0) * 100.0, 0.0), 100.0)
            BarMark(
                x: .value("Ratio", percent),
                y: .value("Condition", item.id.rawValue)
            )
            .foregroundStyle(barColor(for: item.ratio ?? 0.0))
            .cornerRadius(DesignRadiusTokens.sm)
        }
        .chartXScale(domain: 0 ... 100)
        .chartXAxis {
            AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    .foregroundStyle(DesignColorTokens.separatorSubtle)
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(verbatim: "\(Int(number))%")
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textTertiary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let raw = value.as(String.self),
                       let item = availableItems.first(where: { $0.id.rawValue == raw }) {
                        Text(LocalizedStringKey(item.titleKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        }
        .frame(height: IOSAnalysisMetrics.chartHeight)
    }

    /// 5 項目すべての比率および未取得状態の一覧です。
    private var itemsList: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            ForEach(section.items) { item in
                itemRow(item)
            }
        }
    }

    /// 1 項目分の定量行を描画します。
    ///
    /// 責務: 項目名・補助数値・比率文字列（欠損時は未取得扱い）を 1 行に整理します。
    private func itemRow(_ item: DrivingAnalysisPresentation.SevereConditionItem) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(item.titleKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let detail = item.detailText {
                    Text(verbatim: detail)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            Spacer(minLength: 0)
            if item.isAvailable {
                Text(verbatim: item.percentText)
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(barColor(for: item.ratio ?? 0.0))
            } else {
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.common.unavailable",
                    foregroundColor: DesignColorTokens.textTertiary,
                    backgroundColor: DesignColorTokens.backgroundGrouped
                )
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .combine)
    }

    /// 有効データが存在する項目一覧です。
    private var availableItems: [DrivingAnalysisPresentation.SevereConditionItem] {
        section.items.filter(\.isAvailable)
    }

    /// 比率に応じたバー色を返します。
    ///
    /// 責務: 高負荷比率が高い項目をオレンジで控えめに強調し、それ以外はシアンで表示します。
    private func barColor(for ratio: Double) -> Color {
        ratio >= 0.4 ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
    }
}
#endif
