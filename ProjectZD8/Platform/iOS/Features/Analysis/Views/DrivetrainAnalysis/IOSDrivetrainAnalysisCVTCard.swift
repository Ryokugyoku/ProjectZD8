#if os(iOS)
import SwiftUI

/// CVT の連続レシオ範囲・張り付き指標・定速巡航回転数ドリフトを表示するカードです。
struct IOSDrivetrainAnalysisCVTCard: View {
    /// CVT 解析セクション表示モデルです。
    let section: DrivetrainAnalysisPresentation.CVTSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// レシオ範囲・張り付きゲージ・巡航ドリフトセクションを描画します。
    ///
    /// 責務: 無段変速機のレシオ分布と定速巡航時の回転数変化を客観指標として提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            ratioRangeGrid
            stickingSection
            if let drift = section.cruiseDrift {
                cruiseDriftSection(drift)
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-drivetrain-cvt-card")
    }

    /// タイトル・レシオ単位バッジ・算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.drivetrain.cvt.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            DesignStatusCapsuleBadge(
                titleKey: section.ratioUnitKey,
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

    /// 最小・中央値・最大レシオの 3 列タイルです。
    private var ratioRangeGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.cvt.min_ratio",
                valueText: section.minimumRatioText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.cvt.median_ratio",
                valueText: section.medianRatioText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.cvt.max_ratio",
                valueText: section.maximumRatioText
            )
        }
    }

    /// 同一レシオ帯張り付き率・累積時間・観察状態表示ブロックです。
    private var stickingSection: some View {
        let isElevated = section.ratioStickingRatio >= 0.25
        let tint = isElevated ? DesignColorTokens.warningPeakOrange : DesignColorTokens.connectedGreen
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.drivetrain.cvt.sticking_title"))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: "\(section.ratioStickingPercentText) · \(section.ratioStickingDurationText)")
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
            }
            ProgressView(value: min(max(section.ratioStickingRatio, 0.0), 1.0))
                .tint(tint)
            DesignStatusCapsuleBadge(
                titleKey: section.stickingStatusKey,
                foregroundColor: tint,
                backgroundColor: tint.opacity(0.14)
            )
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 定速巡航回転数ドリフトの観測ブロックです。
    ///
    /// 責務: 速度帯・現在中央値・過去比較およびセッション内変化量を並べて提示します。
    private func cruiseDriftSection(_ drift: DrivetrainAnalysisPresentation.CruiseDriftView) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Divider().overlay(DesignColorTokens.separatorSubtle)
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.drivetrain.cvt.drift_title"))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: "\(drift.speedBandText) (n = \(drift.sampleCount))")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            driftTiles(drift)
            Text(LocalizedStringKey(drift.observationKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// ドリフト関連の数値タイル群です。
    ///
    /// 責務: 最新中央値・前回比較・セッション内変化・経時傾きを 2 列で表示します。
    private func driftTiles(_ drift: DrivetrainAnalysisPresentation.CruiseDriftView) -> some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.cvt.current_median_rpm",
                valueText: drift.currentMedianRPMText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.cvt.previous_delta_rpm",
                valueText: drift.previousDeltaRPMText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.cvt.intra_delta_rpm",
                valueText: drift.intraSessionDeltaRPMText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.cvt.intra_slope",
                valueText: drift.intraSessionSlopeText ?? "--"
            )
        }
    }
}
#endif
