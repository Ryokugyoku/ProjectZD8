#if os(macOS)
import SwiftUI

/// 電スロ追従応答（ペダル開度とスロットル開度の追従遅延・追従比）を表示するカードです。
struct MacOSDrivetrainAnalysisThrottleCard: View {
    /// 電スロ追従応答セクションデータです。
    let section: DrivetrainAnalysisPresentation.ThrottleResponseSection

    /// 電スロ追従応答カードを描画します。
    ///
    /// 責務: ペダル/スロットル PID 対応時の追従指標または未計測状態を明示表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                metricsGrid
            } else {
                emptyPlaceholder
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-throttle-card")
    }

    /// 見出しと `ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("analysis.drivetrain.throttle.card_title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.sm)
            if let inspector = section.inspector {
                MacOSDrivetrainAnalysisInspectorButton(
                    inspector: inspector,
                    id: "drivetrain-throttle"
                )
            }
        }
    }

    /// 追従遅延・追従比・ピーク開度・検出回数のタイルグリッドです。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 155), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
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
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.throttle.step_events",
                valueText: "\(section.stepEventCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.drivetrain.throttle.sample_count",
                valueText: "\(section.sampleCount)"
            )
        }
    }

    /// 有効な電スロ比較サンプルがない場合の案内表示です。
    private var emptyPlaceholder: some View {
        Text(LocalizedStringKey("analysis.drivetrain.throttle.empty"))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }
}
#endif
