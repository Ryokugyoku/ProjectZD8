#if os(iOS)
import SwiftUI

/// AT 油温分布（`0x21/0x17` Capability 駆動）を表示するカードです。
struct IOSDrivetrainAnalysisATFCard: View {
    /// AT 油温表示セクションです。
    let section: DrivetrainAnalysisPresentation.ATFTemperatureSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// AT 油温の最高/平均/最低および高温度帯滞在統計を描画します。
    ///
    /// 責務: `21/17` 対応・実測時のみ呼ばれ、温度統計と高温度帯滞在比率を可視化します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                temperatureGrid
                highTemperatureBlock
            } else {
                Text(LocalizedStringKey("analysis.drivetrain.atf.no_data"))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-drivetrain-atf-card")
    }

    /// タイトルおよび算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.drivetrain.atf.title"))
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

    /// 最低・平均・最高 AT 油温の 3 列タイルです。
    private var temperatureGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.atf.min_temp",
                valueText: section.minTemperatureText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.atf.avg_temp",
                valueText: section.averageTemperatureText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.atf.max_temp",
                valueText: section.maxTemperatureText ?? "--",
                badgeKey: (section.highTemperatureRatio ?? 0) > 0 ? "analysis.drivetrain.atf.peak_badge" : nil,
                badgeColor: DesignColorTokens.warningPeakOrange
            )
        }
    }

    /// 高温度帯滞在時間・比率ブロックです。
    private var highTemperatureBlock: some View {
        let ratio = min(max(section.highTemperatureRatio ?? 0.0, 0.0), 1.0)
        let tint = ratio > 0 ? DesignColorTokens.warningPeakOrange : DesignColorTokens.connectedGreen
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.drivetrain.atf.high_band_label"))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let threshold = section.highThresholdText {
                    Text(verbatim: "(>= \(threshold))")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
                Spacer(minLength: 0)
                Text(verbatim: "\(section.highTemperaturePercentText ?? "--") · \(section.highDurationText ?? "--")")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(tint)
            }
            ProgressView(value: ratio)
                .tint(tint)
            HStack {
                Spacer(minLength: 0)
                Text(verbatim: "n = \(section.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }
}
#endif
