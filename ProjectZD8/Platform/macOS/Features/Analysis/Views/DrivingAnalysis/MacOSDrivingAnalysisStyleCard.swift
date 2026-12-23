#if os(macOS)
import SwiftUI

/// 急加減速頻度・定速巡航比率・高回転多用度・アイドリング・車速統計を表示する運転スタイルカードです。
struct MacOSDrivingAnalysisStyleCard: View {
    /// 運転スタイルプロファイル表示データです。
    let section: DrivingAnalysisPresentation.DrivingStyleSection

    /// 運転スタイル集計カードを描画します。
    ///
    /// 責務: 加減速頻度・巡航/高回転/アイドリング比率・回転数および車速統計をタイルと比率バーで表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            metricsGrid
            ratioBarsSection
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-style-card")
    }

    /// 見出しと `ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("analysis.driving.style.card_title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSDrivingAnalysisInspectorButton(
                inspector: section.inspector,
                id: "driving-style"
            )
        }
    }

    /// 急加減速回数・回転数・車速統計の数値タイルグリッドです。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 155), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.harsh_accel",
                valueText: countWithRate(count: section.harshAccelerationCount, rateText: section.harshAccelerationPer100KmText)
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.harsh_brake",
                valueText: countWithRate(count: section.harshBrakingCount, rateText: section.harshBrakingPer100KmText)
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.avg_rpm",
                valueText: section.averageDrivingRPMText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.p95_rpm",
                valueText: section.p95DrivingRPMText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.avg_speed",
                valueText: section.averageSpeedText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.style.max_speed",
                valueText: section.maximumSpeedText ?? "--"
            )
        }
    }

    /// 定速巡航・高回転多用・アイドリング比率のプログレスバー一覧です。
    private var ratioBarsSection: some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            ratioBarRow(
                titleKey: "analysis.driving.style.steady_cruise",
                ratio: section.steadyCruiseRatio,
                valueText: "\(section.steadyCruisePercentText) · \(section.steadyCruiseDurationText)",
                tint: DesignColorTokens.accentCyan
            )
            ratioBarRow(
                titleKey: "analysis.driving.style.high_rpm",
                ratio: section.highRPMUsageRatio,
                valueText: section.highRPMPercentText,
                tint: DesignColorTokens.warningPeakOrange
            )
            ratioBarRow(
                titleKey: "analysis.driving.style.idle",
                ratio: section.idleRatio,
                valueText: "\(section.idlePercentText) · \(section.idleDurationText)",
                tint: DesignColorTokens.textSecondary
            )
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 1 指標分の比率バー行を生成します。
    ///
    /// 責務: 指標ラベル・整形数値・0〜1 クランプ済みプログレスバーを 1 ブロックに整列します。
    private func ratioBarRow(titleKey: String, ratio: Double?, valueText: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
                Text(verbatim: valueText)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            ProgressView(value: min(max(ratio ?? 0, 0), 1))
                .tint(tint)
        }
    }

    /// 回数と 100 km あたり頻度を結合した表示文字列を返します。
    ///
    /// 責務: 頻度値がある場合のみ括弧付きで併記し、欠損時は回数だけを返します。
    private func countWithRate(count: Int, rateText: String?) -> String {
        guard let rateText else { return "\(count)" }
        return "\(count) (\(rateText))"
    }
}
#endif
