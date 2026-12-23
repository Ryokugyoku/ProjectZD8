#if os(iOS)
import SwiftUI

/// 電スロ追従応答（ペダル開度対スロットル開度の追従遅延・追従比）カードです。
struct IOSDrivetrainAnalysisThrottleCard: View {
    /// 電スロ追従応答表示データです。
    let section: DrivetrainAnalysisPresentation.ThrottleResponseSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// 電スロ応答の各指標タイルとサンプル数フッターを描画します。
    ///
    /// 責務: `isVisible` が有効な場合に限り応答統計またはデータ未取得案内を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                metricsGrid
                footerRow
            } else {
                Text(LocalizedStringKey("analysis.drivetrain.throttle.no_data"))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-drivetrain-throttle-card")
    }

    /// タイトルおよび算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.drivetrain.throttle.title"))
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

    /// 平均追従遅延・追従比・ピーク開度の 2 列グリッドです。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.throttle.average_lag",
                valueText: section.averageLagText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.throttle.tracking_ratio",
                valueText: section.medianTrackingRatioText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.throttle.peak_pedal",
                valueText: section.peakPedalPercentText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.throttle.peak_throttle",
                valueText: section.peakThrottlePercentText ?? "--"
            )
        }
    }

    /// 踏み込みステップ回数とペアサンプル件数のフッターです。
    private var footerRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(LocalizedStringKey("analysis.drivetrain.throttle.step_events"))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: "\(section.stepEventCount)")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Text(verbatim: "n = \(section.sampleCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
        }
    }
}
#endif
