#if os(iOS)
import SwiftUI
import ZD8Domain

/// 始動側（バッテリー側）と充電側（オルタネーター側）の電圧傾向切り分けカードです。
struct IOSElectricalAnalysisSourceIsolationCard: View {
    /// 始動側・充電側切り分けセクションです。
    let section: ElectricalAnalysisPresentation.SourceIsolationSection
    /// 算出根拠インスペクターを開くコールバックです。
    let onOpenInspector: () -> Void

    /// 始動側と充電側の客観観察ステータスおよび該当セッション件数を描画します。
    ///
    /// 責務: 診断断定表現を避けた傾向切り分けと関連セッション回数を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            batteryBlock
            alternatorBlock
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-electrical-isolation-card")
    }

    /// タイトルおよび算出根拠 `ⓘ` ボタンの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.electrical.source_isolation.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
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

    /// 始動側（バッテリー側）傾向ブロックです。
    private var batteryBlock: some View {
        let color = statusColor(section.batteryStatus)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.electrical.source_isolation.starting_side"))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                DesignStatusCapsuleBadge(
                    titleKey: section.batteryStatusKey,
                    foregroundColor: color,
                    backgroundColor: color.opacity(0.14)
                )
            }
            Text(LocalizedStringKey(section.batterySummaryKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            metricLine(
                titleKey: "analysis.electrical.source_isolation.low_starting_count",
                value: "\(section.lowStartingVoltageSessionCount)"
            )
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 充電側（オルタネーター側）傾向ブロックです。
    private var alternatorBlock: some View {
        let color = statusColor(section.alternatorStatus)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.electrical.source_isolation.charging_side"))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                DesignStatusCapsuleBadge(
                    titleKey: section.alternatorStatusKey,
                    foregroundColor: color,
                    backgroundColor: color.opacity(0.14)
                )
            }
            Text(LocalizedStringKey(section.alternatorSummaryKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DesignSpacingTokens.md) {
                metricLine(
                    titleKey: "analysis.electrical.source_isolation.low_charging_count",
                    value: "\(section.lowChargingVoltageSessionCount)"
                )
                metricLine(
                    titleKey: "analysis.electrical.source_isolation.high_charging_count",
                    value: "\(section.highChargingVoltageSessionCount)"
                )
            }
            if section.isChargingVoltageUnstableObserved {
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.electrical.source_isolation.variation_badge",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
                )
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 項目名と件数値を並べる小行です。
    ///
    /// 責務: ラベルと等幅数字の該当件数をコンパクトに表示します。
    private func metricLine(titleKey: String, value: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
    }

    /// 観察ステータスに対応する色を返します。
    ///
    /// 責務: 安定・確認目安・データ不足をデザインシステム配色へ変換します。
    private func statusColor(
        _ status: ElectricalHealthAnalysisResult.SourceTendencyAssessment.ObservationStatus
    ) -> Color {
        switch status {
        case .stable: DesignColorTokens.connectedGreen
        case .attentionRecommended: DesignColorTokens.warningPeakOrange
        case .insufficientData: DesignColorTokens.textTertiary
        }
    }
}
#endif
