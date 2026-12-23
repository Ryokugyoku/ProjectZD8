#if os(macOS)
import SwiftUI

/// CVT の連続レシオ範囲・張り付き指標・定速巡航回転数ドリフトを表示するカードです。
struct MacOSDrivetrainAnalysisCVTCard: View {
    /// CVT 解析セクションデータです。
    let section: DrivetrainAnalysisPresentation.CVTSection

    /// CVT 解析カードを描画します。
    ///
    /// 責務: 連続レシオ範囲・張り付き滞在率・定速巡航回転数ドリフトを客観的観察指標として表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            ratioRangeSection
            stickingSection
            if let cruiseDrift = section.cruiseDrift {
                cruiseDriftSection(cruiseDrift)
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-cvt-card")
    }

    /// 見出し・レシオ単位バッジ・`ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.drivetrain.cvt.card_title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: section.ratioUnitKey,
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                )
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSDrivetrainAnalysisInspectorButton(
                inspector: section.inspector,
                id: "drivetrain-cvt"
            )
        }
    }

    /// 連続レシオの最小・中央値・最大値を示すタイル群です。
    private var ratioRangeSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.drivetrain.cvt.ratio_range_title"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            HStack(spacing: MacOSAnalysisMetrics.gridSpacing) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.drivetrain.cvt.ratio_min",
                    valueText: section.minimumRatioText
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.drivetrain.cvt.ratio_median",
                    valueText: section.medianRatioText
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.drivetrain.cvt.ratio_max",
                    valueText: section.maximumRatioText
                )
            }
        }
    }

    /// レシオ張り付き滞在比率と累積時間の表示ブロックです。
    private var stickingSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey("analysis.drivetrain.cvt.sticking_title"))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: section.stickingStatusKey,
                    foregroundColor: stickingBadgeColor,
                    backgroundColor: stickingBadgeColor.opacity(0.14)
                )
                Spacer(minLength: 0)
                Text(verbatim: "\(section.ratioStickingPercentText) · \(section.ratioStickingDurationText)")
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            ProgressView(value: min(max(section.ratioStickingRatio, 0), 1))
                .tint(stickingBadgeColor)
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 定速巡航回転数ドリフトの観測比較ブロックを構築します。
    ///
    /// 責務: 対象速度帯の最新・過去参照・セッション内差分と傾きを整理表示します。
    private func cruiseDriftSection(_ drift: DrivetrainAnalysisPresentation.CruiseDriftView) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey("analysis.drivetrain.cvt.drift_title"))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: drift.observationKey,
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                )
                Spacer(minLength: 0)
                Text(verbatim: "\(drift.speedBandText) (n = \(drift.sampleCount))")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), spacing: MacOSAnalysisMetrics.gridSpacing)],
                spacing: MacOSAnalysisMetrics.gridSpacing
            ) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.drivetrain.cvt.drift_current_rpm",
                    valueText: drift.currentMedianRPMText
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.drivetrain.cvt.drift_previous_rpm",
                    valueText: drift.previousMedianRPMText ?? "--"
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.drivetrain.cvt.drift_previous_delta",
                    valueText: drift.previousDeltaRPMText ?? "--"
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.drivetrain.cvt.drift_intra_delta",
                    valueText: drift.intraSessionDeltaRPMText ?? "--"
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.drivetrain.cvt.drift_intra_slope",
                    valueText: drift.intraSessionSlopeText ?? "--"
                )
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// レシオ張り付き比率に応じたアクセントカラーです。
    private var stickingBadgeColor: Color {
        section.ratioStickingRatio >= 0.25 ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
    }
}
#endif
