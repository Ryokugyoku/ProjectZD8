#if os(macOS)
import Charts
import SwiftUI

/// 有段ミッション（MT/AT/DCT）の 0.5 秒ギア段滞在棒グラフとシフト頻度を表示するカードです。
struct MacOSDrivetrainAnalysisSteppedCard: View {
    /// 有段トランスミッション集計セクションデータです。
    let section: DrivetrainAnalysisPresentation.SteppedSection

    /// 有段ギア段滞在チャートと詳細テーブルを描画します。
    ///
    /// 責務: 0.5 秒ウィンドウ基準のギア別滞在比率棒グラフ・シフト頻度・ギア別 RPM 表を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            shiftSummaryRow
            if section.gearRows.isEmpty {
                emptyGearPlaceholder
            } else {
                gearUsageChart
                gearRowsTable
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-stepped-card")
    }

    /// 見出し・ギア比算出元バッジ・`ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.drivetrain.stepped.card_title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: section.ratioSourceKey,
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                )
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSDrivetrainAnalysisInspectorButton(
                inspector: section.inspector,
                id: "drivetrain-stepped"
            )
        }
    }

    /// 確定シフト回数と 1 分あたりシフト頻度の KPI 行です。
    private var shiftSummaryRow: some View {
        HStack(spacing: MacOSAnalysisMetrics.gridSpacing) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.stepped.total_shifts",
                valueText: "\(section.totalShiftCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.stepped.shifts_per_min",
                valueText: section.shiftsPerMinuteText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.stepped.detected_gears",
                valueText: "\(section.gearRows.count)"
            )
        }
    }

    /// Swift Charts `BarMark` によるギア段滞在比率棒グラフです。
    private var gearUsageChart: some View {
        Chart(section.gearRows) { row in
            BarMark(
                x: .value(LocalizedStringKey("analysis.drivetrain.stepped.axis.gear"), row.gearLabel),
                y: .value(LocalizedStringKey("analysis.drivetrain.stepped.axis.usage"), row.usageRatio * 100.0)
            )
            .foregroundStyle(DesignColorTokens.accentCyan)
            .cornerRadius(DesignRadiusTokens.sm)
            .annotation(position: .top) {
                Text(verbatim: row.usagePercentText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .chartYScale(domain: 0...chartUpperPercentBound)
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let percent = value.as(Double.self) {
                        Text(verbatim: "\(Int(percent.rounded()))%")
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
        }
        .frame(height: MacOSAnalysisMetrics.chartHeight)
        .accessibilityIdentifier("macos-drivetrain-stepped-chart")
    }

    /// 段数昇順のギア別滞在・回転数明細テーブルです。
    private var gearRowsTable: some View {
        VStack(spacing: 0) {
            ForEach(Array(section.gearRows.enumerated()), id: \.element.id) { index, row in
                if index > 0 {
                    Divider().overlay(DesignColorTokens.separatorSubtle)
                }
                gearRowView(row)
            }
        }
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
    }

    /// 1 ギア段分の滞在・回転数・基準比行を構築します。
    ///
    /// 責務: ギア段名・基準比・滞在時間・滞在比率・平均/範囲 RPM を等幅数字で整列表示します。
    private func gearRowView(_ row: DrivetrainAnalysisPresentation.GearRow) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(verbatim: row.gearLabel)
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .frame(width: 40, alignment: .leading)
                Text(verbatim: "(\(row.referenceRatioText))")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            Text(verbatim: row.durationText)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: row.usagePercentText)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 60, alignment: .trailing)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: row.averageRPMText)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: row.rpmRangeText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            .frame(minWidth: 120, alignment: .trailing)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .accessibilityElement(children: .combine)
    }

    /// 有効なギア段サンプルが存在しない場合のプレースホルダーです。
    private var emptyGearPlaceholder: some View {
        Text(LocalizedStringKey("analysis.drivetrain.stepped.empty"))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 棒グラフ Y 軸の適切な上限値（%・余白込み）を算出します。
    private var chartUpperPercentBound: Double {
        let maxUsage = section.gearRows.map { $0.usageRatio * 100.0 }.max() ?? 0.0
        return min(100.0, max(25.0, (maxUsage * 1.2).rounded(.up)))
    }
}
#endif
