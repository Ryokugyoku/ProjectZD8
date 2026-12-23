#if os(iOS)
import SwiftUI
import ZD8Domain

/// 充電収支バランス（短距離走行比率・適正充電電圧帯滞在比率）カードです。
struct IOSElectricalAnalysisChargingBalanceCard: View {
    /// 充電収支バランス表示データです。
    let section: ElectricalAnalysisPresentation.ChargingBalanceSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// 収支ステータス・短距離比率・適正充電帯滞在時間を描画します。
    ///
    /// 責務: 走行距離構成と充電電圧保持時間のバランスを直感的に提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            statusBanner
            metricsGrid
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-electrical-balance-card")
    }

    /// タイトル・スコア・算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.electrical.charging_balance.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Text(verbatim: section.formattedBalanceScore)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(statusColor)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, DesignSpacingTokens.xs)
                .background(statusColor.opacity(0.14), in: Capsule())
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

    /// 収支バランス状態バッジ行です。
    private var statusBanner: some View {
        DesignStatusCapsuleBadge(
            titleKey: section.statusKey,
            foregroundColor: statusColor,
            backgroundColor: statusColor.opacity(0.14)
        )
    }

    /// 短距離走行比率と適正充電帯滞在時間の 2 列タイルです。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSAnalysisMetrics.gridSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.charging_balance.short_trip_ratio",
                valueText: "\(section.shortTripPercentText) (\(section.shortTripCount)/\(section.evaluatedTripCount))"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.electrical.charging_balance.adequate_charging",
                valueText: "\(section.adequateChargingPercentText) (\(section.adequateChargingDurationText))"
            )
        }
    }

    /// バランス状態に応じた色を返します。
    private var statusColor: Color {
        switch section.status {
        case .balanced: DesignColorTokens.connectedGreen
        case .lowRecoveryTendency: DesignColorTokens.warningPeakOrange
        case .insufficientData: DesignColorTokens.textTertiary
        }
    }
}
#endif
