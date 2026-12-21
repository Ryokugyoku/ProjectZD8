#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 車両コンディション・性能総括画面の過去比較・オンデバイス AI 総括・直近整備参考カードです。
///
/// `.insufficientData` の透明表示・単発変化と継続変化の区別・安全構造化整備項目のみを 1 枚のカードに統合します。
struct MacOSVehicleConditionTrendSummaryCard: View {
    /// 過去傾向比較サマリーです。
    let comparison: VehicleConditionSummaryPresentation.ComparisonSummary
    /// オンデバイス AI 車両総括の生成段階です。
    let narrativePhase: SessionAnalysisNarrativePhase
    /// 自由記述を除外した直近整備イベント参考一覧です。
    let maintenanceItems: [VehicleConditionSummaryPresentation.MaintenanceItem]
    /// 解析対象セッションが 1 件以上存在するかを示します。
    let hasAnalyzedSessions: Bool
    /// AI 車両総括の生成・再試行要求コールバックです。
    let onRequestNarrative: () -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 過去比較・AI 車両総括・整備イベントの 3 セクションを描画します。
    ///
    /// 責務: 禁止表現を含まない比較状態と任意 AI 総括および整備参考を 1pt 区切り線で整理して表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            comparisonSection
            hairlineDivider
            aiSummarySection
            hairlineDivider
            maintenanceSection
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSVehicleConditionSummaryMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-vehicle-condition-trend-summary-card")
    }

    /// 過去セッション傾向比較・継続性区分・透明注記セクションです。
    private var comparisonSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("analysis.condition.trend_summary.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: DesignSpacingTokens.xs)
                DesignStatusCapsuleBadge(
                    titleKey: comparison.statusKey,
                    foregroundColor: comparison.status == .compared ? DesignColorTokens.accentCyan : DesignColorTokens.warningPeakOrange,
                    backgroundColor: (comparison.status == .compared ? DesignColorTokens.accentCyan : DesignColorTokens.warningPeakOrange).opacity(0.14)
                )
                DesignStatusCapsuleBadge(
                    titleKey: comparison.persistenceKey,
                    foregroundColor: persistenceColor,
                    backgroundColor: persistenceColor.opacity(0.14)
                )
            }

            if comparison.status == .compared, let score = comparison.overallChangeScore {
                HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
                    Text("analysis.condition.trend_summary.score_label")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(score, format: .number.precision(.fractionLength(2)).locale(locale))
                        .designNumericFont(DesignTypographyTokens.kpiValue)
                        .foregroundStyle(
                            score >= MacOSVehicleConditionSummaryMetrics.deviationThreshold
                                ? DesignColorTokens.warningPeakOrange
                                : DesignColorTokens.accentCyan
                        )
                }
            } else {
                DesignStatusNoticeRow(
                    systemImage: "chart.line.flattrend.xyaxis",
                    iconColor: DesignColorTokens.warningPeakOrange,
                    titleKey: "analysis.condition.trend_summary.insufficient_title",
                    messageKey: comparison.statusKey
                )
                if let detail = comparison.insufficientDataMessage {
                    Text(verbatim: detail.resolve(locale: locale))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let outOfRange = comparison.excludedOutOfRangeMessage {
                noteRow(outOfRange.resolve(locale: locale), symbol: "exclamationmark.circle")
            }
            ForEach(Array(comparison.notes.enumerated()), id: \.offset) { _, note in
                noteRow(note.resolve(locale: locale), symbol: "info.circle")
            }
        }
    }

    /// オンデバイス AI 車両総括セクションです。
    private var aiSummarySection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Label("analysis.condition.ai_vehicle.title", systemImage: "sparkles")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.ai_summary.badge.on_device",
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                )
                Spacer(minLength: DesignSpacingTokens.xs)
                if hasAnalyzedSessions {
                    aiActionButton
                }
            }
            aiNarrativeContent
        }
    }

    /// AI 総括生成段階に応じた生成/再試行ボタンです。
    @ViewBuilder
    private var aiActionButton: some View {
        switch narrativePhase {
        case .idle:
            Button("analysis.ai_summary.action.generate", action: onRequestNarrative)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
        case .generating:
            ProgressView().controlSize(.small)
        case .available:
            Button("analysis.ai_summary.action.retry", action: onRequestNarrative)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
        case let .unavailable(reason):
            if reason != .unsupportedHardware {
                Button("analysis.ai_summary.action.retry", action: onRequestNarrative)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(DesignColorTokens.accentCyan)
            }
        }
    }

    /// AI 総括生成結果またはフォールバック表示です。
    @ViewBuilder
    private var aiNarrativeContent: some View {
        switch narrativePhase {
        case .idle:
            Text("analysis.ai_summary.disclaimer")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        case .generating:
            HStack(spacing: DesignSpacingTokens.sm) {
                ProgressView().controlSize(.small)
                Text("analysis.ai_summary.loading")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        case let .available(narrative):
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: narrative.headline)
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: narrative.summary)
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("analysis.ai_summary.disclaimer")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
        case let .unavailable(reason):
            Text(LocalizedStringKey(reason.localizationKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 構造化項目のみを表示する直近整備イベント参考セクションです。
    private var maintenanceSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Label("analysis.condition.maintenance.title", systemImage: "wrench.and.screwdriver")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if maintenanceItems.isEmpty {
                Text("analysis.condition.maintenance.empty")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                ForEach(Array(maintenanceItems.enumerated()), id: \.offset) { _, item in
                    maintenanceRow(item)
                }
            }
        }
    }

    /// 自由記述を含まない 1 件の整備参考行を描画します。
    private func maintenanceRow(_ item: VehicleConditionSummaryPresentation.MaintenanceItem) -> some View {
        let daysAgoText = VehicleConditionLocalizedMessage(
            key: "analysis.condition.maintenance.days_ago",
            arguments: [.int(item.daysSincePerformed)]
        ).resolve(locale: locale)

        return HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    DesignStatusCapsuleBadge(
                        titleKey: item.kindKey,
                        foregroundColor: DesignColorTokens.accentCyan,
                        backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                    )
                    if item.isDamageReport {
                        DesignStatusCapsuleBadge(
                            titleKey: "analysis.condition.maintenance.damage_badge",
                            foregroundColor: DesignColorTokens.warningPeakOrange,
                            backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
                        )
                    }
                    Text(verbatim: daysAgoText)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                if !item.workTypeKeys.isEmpty {
                    let workTypesText = item.workTypeKeys
                        .map { VehicleConditionLocalizedMessage(key: $0).resolve(locale: locale) }
                        .joined(separator: " · ")
                    Text(verbatim: workTypesText)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            if let odometer = item.odometerKilometers, odometer.isFinite {
                Text(verbatim: "\(odometer.formatted(.number.precision(.fractionLength(0...0)).locale(locale))) km")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 透明注記 1 行を描画します。
    private func noteRow(_ text: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
            Image(systemName: symbol)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 継続性区分に対応するバッジ色です（継続傾向のみオレンジで注意喚起）。
    private var persistenceColor: Color {
        switch comparison.persistence {
        case .persistent: DesignColorTokens.warningPeakOrange
        case .singleSession: DesignColorTokens.accentCyan
        case .insufficientData: DesignColorTokens.textSecondary
        }
    }

    /// 1pt ヘアライン区切り線です。
    private var hairlineDivider: some View {
        Rectangle()
            .fill(DesignColorTokens.separatorSubtle)
            .frame(height: MacOSVehicleConditionSummaryMetrics.hairlineWidth)
    }
}
#endif
