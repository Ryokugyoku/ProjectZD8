#if os(iOS)
import Charts
import SwiftUI
import ZD8Domain

/// 有段トランスミッション（MT/AT/DCT）の 0.5 秒ギア段滞在棒グラフ＆シフト頻度カードです。
struct IOSDrivetrainAnalysisSteppedCard: View {
    /// 有段ミッション集計セクションです。
    let section: DrivetrainAnalysisPresentation.SteppedSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// シフト頻度統計・ギア段滞在棒グラフ・段別一覧を描画します。
    ///
    /// 責務: Swift Charts による段別滞在率の可視化と各段の回転数レンジ表を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            summaryGrid
            if section.gearRows.isEmpty {
                Text(LocalizedStringKey("analysis.drivetrain.stepped.empty"))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                gearUsageChart
                gearRowsList
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-drivetrain-stepped-card")
    }

    /// タイトル・割り当て基準バッジ・算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.drivetrain.stepped.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            DesignStatusCapsuleBadge(
                titleKey: section.ratioSourceKey,
                foregroundColor: DesignColorTokens.accentCyan,
                backgroundColor: DesignColorTokens.accentCyan.opacity(0.12)
            )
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

    /// 確定シフト回数と 1 分あたりシフト頻度の 2 列タイルです。
    private var summaryGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.stepped.shift_count",
                valueText: "\(section.totalShiftCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.stepped.shift_frequency",
                valueText: section.shiftsPerMinuteText ?? "--"
            )
        }
    }

    /// 0.5 秒ウィンドウに基づくギア段別滞在率の棒グラフです。
    private var gearUsageChart: some View {
        Chart(section.gearRows) { row in
            BarMark(
                x: .value("Gear", row.gearLabel),
                y: .value("Usage", max(0, min(row.usageRatio * 100.0, 100.0)))
            )
            .foregroundStyle(DesignColorTokens.accentCyan.gradient)
            .cornerRadius(DesignRadiusTokens.sm)
        }
        .chartYScale(domain: 0 ... 100)
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    .foregroundStyle(DesignColorTokens.separatorSubtle)
                AxisValueLabel {
                    if let percent = value.as(Double.self) {
                        Text(verbatim: "\(Int(percent))%")
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textTertiary)
                    }
                }
            }
        }
        .frame(height: IOSAnalysisMetrics.chartHeight)
    }

    /// ギア段別の代表比・滞在時間・回転数レンジ一覧です。
    private var gearRowsList: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            ForEach(section.gearRows) { row in
                gearRowView(row)
            }
        }
    }

    /// 1 ギア段分の統計行を描画します。
    ///
    /// 責務: 段数・基準比・滞在率/時間・平均/レンジ回転数をコンパクトに配置します。
    private func gearRowView(_ row: DrivetrainAnalysisPresentation.GearRow) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(verbatim: row.gearLabel)
                        .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(verbatim: "(\(row.referenceRatioText))")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Text(verbatim: "\(row.averageRPMText) · \(row.rpmRangeText)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(verbatim: row.usagePercentText)
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                Text(verbatim: row.durationText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .combine)
    }
}
#endif
