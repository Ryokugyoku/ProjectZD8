#if os(macOS)
import SwiftUI
import ZD8Domain

/// 充電収支バランス（短距離比率と適正充電帯滞在時間）を表示するカードです。
struct MacOSElectricalAnalysisChargingBalanceCard: View {
    /// 充電収支バランスセクションデータです。
    let section: ElectricalAnalysisPresentation.ChargingBalanceSection

    /// 充電収支バランスカードを描画します。
    ///
    /// 責務: 収支バランスゲージ・状態バッジ・短距離比率・適正充電電圧帯滞在時間を整列表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
                DesignCircularGaugeCanvas(
                    progress: (section.balanceScore ?? 0) / 100.0,
                    centerText: section.formattedBalanceScore,
                    subtitleText: nil,
                    accentColor: statusColor,
                    diameter: 96
                )
                metricsColumn
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-electrical-charging-balance-card")
    }

    /// 見出し・バランス状態バッジ・`ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.electrical.charging_balance.title"))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: section.statusKey,
                    foregroundColor: statusColor,
                    backgroundColor: statusColor.opacity(0.14)
                )
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSElectricalAnalysisInspectorButton(
                inspector: section.inspector,
                id: "electrical-charging-balance"
            )
        }
    }

    /// 短距離比率と適正充電滞在時間の指標タイル群です。
    private var metricsColumn: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 170), spacing: MacOSAnalysisMetrics.gridSpacing)],
            spacing: MacOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.charging_balance.short_trip_ratio",
                valueText: "\(section.shortTripPercentText) (\(section.shortTripCount)/\(section.evaluatedTripCount))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.charging_balance.adequate_duration",
                valueText: "\(section.adequateChargingPercentText) (\(section.adequateChargingDurationText) / \(section.totalObservedDurationText))"
            )
        }
    }

    /// バランス状態に応じたアクセントカラーを返します。
    private var statusColor: Color {
        switch section.status {
        case .insufficientData: DesignColorTokens.textSecondary
        case .balanced: DesignColorTokens.connectedGreen
        case .lowRecoveryTendency: DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
