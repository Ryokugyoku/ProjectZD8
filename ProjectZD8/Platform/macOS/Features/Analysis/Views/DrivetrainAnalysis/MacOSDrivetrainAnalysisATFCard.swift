#if os(macOS)
import SwiftUI

/// AT 油温（`0x21/0x17`）の分布統計と高温度帯滞在時間を表示する Capability 駆動カードです。
struct MacOSDrivetrainAnalysisATFCard: View {
    /// AT 油温セクションデータです。
    let section: DrivetrainAnalysisPresentation.ATFTemperatureSection

    /// AT 油温分布カードを描画します。
    ///
    /// 責務: 最高/平均/最低油温および高温度帯滞在比率を等幅数字で表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                metricsGrid
                if let ratio = section.highTemperatureRatio {
                    highTemperatureBar(ratio: ratio)
                }
            } else {
                emptyPlaceholder
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-atf-card")
    }

    /// 見出し・PID バッジ・`ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.drivetrain.atf.card_title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.drivetrain.atf.pid_badge",
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                )
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            if let inspector = section.inspector {
                MacOSDrivetrainAnalysisInspectorButton(
                    inspector: inspector,
                    id: "drivetrain-atf"
                )
            }
        }
    }

    /// 最高・平均・最低油温とサンプル数のタイルグリッドです。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 155), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.atf.max_temp",
                valueText: section.maxTemperatureText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.atf.avg_temp",
                valueText: section.averageTemperatureText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.atf.min_temp",
                valueText: section.minTemperatureText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.atf.high_threshold",
                valueText: section.highThresholdText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.atf.sample_count",
                valueText: "\(section.sampleCount)"
            )
        }
    }

    /// 高温度帯滞在時間と滞在比率のプログレスバーです。
    ///
    /// 責務: しきい値以上の温度帯における累積滞在時間と比率を視覚化します。
    private func highTemperatureBar(ratio: Double) -> some View {
        let clamped = min(max(ratio, 0), 1)
        let tintColor = clamped >= 0.15 ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack {
                Text(LocalizedStringKey("analysis.drivetrain.atf.high_duration_ratio"))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: "\(section.highTemperaturePercentText ?? "--") · \(section.highDurationText ?? "--")")
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            ProgressView(value: clamped)
                .tint(tintColor)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// `0x21/0x17` 対応車両で実測サンプルがまだない場合の案内表示です。
    private var emptyPlaceholder: some View {
        Text(LocalizedStringKey("analysis.drivetrain.atf.empty"))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }
}
#endif
