#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の車両コンディション・性能総括画面で過去傾向比較・オンデバイス AI 総括・直近整備参考を提示するカードです。
struct IOSVehicleConditionTrendSummaryCard: View {
    /// 過去セッション傾向比較の純粋サマリーです。
    let comparison: VehicleConditionSummaryPresentation.ComparisonSummary
    /// オンデバイス AI 車両総括の生成段階です。
    let narrativePhase: SessionAnalysisNarrativePhase
    /// 自由記述を含まない直近整備イベント参考一覧です。
    let maintenanceItems: [VehicleConditionSummaryPresentation.MaintenanceItem]
    /// AI 車両総括の生成または再試行を要求するアクションです。
    let onRequestNarrative: () -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 過去比較結果・AI 車両総括・整備参考セクションを縦に配置します。
    ///
    /// 責務: データ不足状態や単発／継続の区別を誤認なく提示し、自由記述のない構造化整備参考のみを併記します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.cardSpacing) {
            comparisonSection
            Divider()
            aiVehicleSection
            Divider()
            maintenanceSection
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
        .accessibilityIdentifier("ios-vehicle-condition-trend-summary")
    }

    /// 過去セッション傾向比較と透明注記セクションです。
    private var comparisonSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text("analysis.condition.trend_summary.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                DesignStatusCapsuleBadge(
                    titleKey: comparison.statusKey,
                    foregroundColor: comparisonStatusColor,
                    backgroundColor: comparisonStatusColor.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
                )
            }
            comparisonMetricBlock
            if let outOfRange = comparison.excludedOutOfRangeMessage {
                noteRow(outOfRange.resolve(locale: locale), systemImage: "line.3.horizontal.decrease.circle")
            }
            ForEach(Array(comparison.notes.enumerated()), id: \.offset) { _, note in
                noteRow(note.resolve(locale: locale), systemImage: "info.circle")
            }
        }
    }

    /// 比較成立時の変化スコア＆継続性、または `.insufficientData` 明示表示です。
    @ViewBuilder
    private var comparisonMetricBlock: some View {
        if comparison.status == .insufficientData {
            VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
                Label("analysis.condition.trend_summary.insufficient_title", systemImage: "exclamationmark.triangle.fill")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                if let detail = comparison.insufficientDataMessage {
                    Text(verbatim: detail.resolve(locale: locale))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                DesignColorTokens.warningPeakOrange.opacity(IOSVehicleConditionSummaryMetrics.tintCardOpacity),
                in: DesignRadiusTokens.shape(IOSVehicleConditionSummaryMetrics.tileCornerRadius)
            )
        } else {
            HStack(spacing: DesignSpacingTokens.sm) {
                if let score = comparison.overallChangeScore {
                    let scoreColor = score >= 1.5 ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.condition.trend_summary.score_label",
                        valueText: score.formatted(.number.precision(.fractionLength(2)).locale(locale)),
                        badgeKey: comparison.persistenceKey,
                        badgeColor: persistenceColor
                    )
                    .overlay {
                        DesignRadiusTokens.shape(IOSVehicleConditionSummaryMetrics.tileCornerRadius)
                            .strokeBorder(scoreColor.opacity(0.35), lineWidth: IOSVehicleConditionSummaryMetrics.hairlineWidth)
                    }
                } else {
                    DesignStatusCapsuleBadge(
                        titleKey: comparison.persistenceKey,
                        foregroundColor: persistenceColor,
                        backgroundColor: persistenceColor.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
                    )
                }
            }
        }
    }

    /// オンデバイス AI 車両コンディション総括セクションです。
    private var aiVehicleSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Label("analysis.condition.ai_vehicle.title", systemImage: "sparkles")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.ai_summary.badge.on_device",
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
                )
                Spacer(minLength: 0)
                aiActionControl
            }
            aiBodyContent
        }
    }

    /// AI 車両総括の生成・再生成コントロールです。
    @ViewBuilder
    private var aiActionControl: some View {
        switch narrativePhase {
        case .idle:
            Button("analysis.ai_summary.action.generate", action: onRequestNarrative)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
        case .generating:
            ProgressView()
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
        case .available:
            Button("analysis.ai_summary.action.retry", action: onRequestNarrative)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .tint(DesignColorTokens.accentCyan)
        case let .unavailable(reason):
            if reason != .unsupportedHardware {
                Button("analysis.ai_summary.action.retry", action: onRequestNarrative)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                    .tint(DesignColorTokens.accentCyan)
            }
        }
    }

    /// AI 車両総括の生成状態に応じた本文です。
    @ViewBuilder
    private var aiBodyContent: some View {
        switch narrativePhase {
        case .idle:
            EmptyView()
        case .generating:
            HStack(spacing: DesignSpacingTokens.sm) {
                ProgressView()
                    .tint(DesignColorTokens.accentCyan)
                Text("analysis.ai_summary.loading")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        case let .available(narrative):
            VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
                Text(verbatim: narrative.headline)
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: narrative.summary)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !narrative.drivingBehaviorNote.isEmpty {
                    Text(verbatim: narrative.drivingBehaviorNote)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("analysis.ai_summary.disclaimer")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case let .unavailable(reason):
            Text(LocalizedStringKey(reason.localizationKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 安全な構造化整備イベントの参考一覧セクションです。
    private var maintenanceSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("analysis.condition.maintenance.title")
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

    /// 1 件の構造化整備参考行です（自由記述は含みません）。
    private func maintenanceRow(_ item: VehicleConditionSummaryPresentation.MaintenanceItem) -> some View {
        let daysText = VehicleConditionLocalizedMessage(
            key: "analysis.condition.maintenance.days_ago",
            arguments: [.int(item.daysSincePerformed)]
        ).resolve(locale: locale)
        let workText = item.workTypeKeys
            .map { VehicleConditionLocalizedMessage(key: $0).resolve(locale: locale) }
            .joined(separator: " / ")
        return VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(item.performedAt, format: Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: daysText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
                DesignStatusCapsuleBadge(
                    titleKey: item.kindKey,
                    foregroundColor: item.isDamageReport ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan,
                    backgroundColor: (item.isDamageReport ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan)
                        .opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
                )
            }
            HStack(spacing: DesignSpacingTokens.sm) {
                if !workText.isEmpty {
                    Text(verbatim: workText)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                if let odometer = item.odometerKilometers, odometer.isFinite {
                    Text(verbatim: "\(odometer.formatted(.number.precision(.fractionLength(0)).locale(locale))) km")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
                if item.isDamageReport {
                    DesignStatusCapsuleBadge(
                        titleKey: "analysis.condition.maintenance.damage_badge",
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(
                            IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity
                        )
                    )
                }
            }
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(IOSVehicleConditionSummaryMetrics.tileCornerRadius)
        )
    }

    /// 除外件数や重整備等の透明注記 1 行です。
    private func noteRow(_ text: String, systemImage: String) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(DesignColorTokens.accentCyan)
        }
        .designNumericFont(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 比較ステータスに対応する配色です。
    private var comparisonStatusColor: Color {
        comparison.status == .compared ? DesignColorTokens.accentCyan : DesignColorTokens.warningPeakOrange
    }

    /// 継続性区分に対応する配色です。
    private var persistenceColor: Color {
        switch comparison.persistence {
        case .persistent: DesignColorTokens.warningPeakOrange
        case .singleSession: DesignColorTokens.accentCyan
        case .insufficientData: DesignColorTokens.textSecondary
        }
    }
}
#endif
