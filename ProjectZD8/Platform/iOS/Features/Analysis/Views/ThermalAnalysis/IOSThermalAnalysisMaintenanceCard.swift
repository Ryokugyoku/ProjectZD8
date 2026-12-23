#if os(iOS)
import SwiftUI

/// 熱マネジメント解析画面専用の「熱マネジメント系整備記録・次回目安」セクションカードです。
struct IOSThermalAnalysisMaintenanceCard: View {
    /// 熱マネジメントドメインへ厳密分離された整備セクションです。
    let section: AnalysisMaintenanceCarePresentation.DomainSection
    /// 環境ロケールです。
    @Environment(\.locale) private var locale

    /// 熱マネジメント系次回目安と完了済み整備履歴を描画します。
    ///
    /// 責務: 他ドメイン項目を混在させず、熱系整備記録のみを客観表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            Text(LocalizedStringKey(section.titleKey))
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if section.isEmpty {
                Text(LocalizedStringKey(section.emptyMessageKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                dueItemsSection
                recordItemsSection
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-thermal-maintenance-card")
    }

    /// 熱マネジメント系次回設定目安一覧です。
    @ViewBuilder
    private var dueItemsSection: some View {
        if !section.dueItems.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.maintenance.due_section_title"))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                ForEach(section.dueItems) { item in
                    dueRow(item)
                }
            }
        }
    }

    /// 熱マネジメント系完了済み整備履歴一覧です。
    @ViewBuilder
    private var recordItemsSection: some View {
        if !section.recordItems.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.maintenance.records_section_title"))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                ForEach(section.recordItems) { record in
                    recordRow(record)
                }
            }
        }
    }

    /// 次回設定目安 1 件分の行を構築します。
    ///
    /// 責務: 部品名・余裕段階バッジ・単純差テキストを揃えて表示します。
    private func dueRow(_ item: AnalysisMaintenanceCarePresentation.CareItem) -> some View {
        let color = levelColor(item.level)
        let diffText = item.localizedDifferenceText(locale: locale)
        return HStack(spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(item.partNameKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: diffText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            DesignStatusCapsuleBadge(
                titleKey: item.levelKey,
                foregroundColor: color,
                backgroundColor: color.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
            )
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius))
    }

    /// 完了済み整備履歴 1 件分の行を構築します。
    ///
    /// 責務: 部品名・作業種別・実施日・走行距離・仕様サマリーを表示します。
    private func recordRow(_ record: AnalysisMaintenanceCarePresentation.RecordItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: DesignSpacingTokens.xs) {
                recordTitle(record)
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                DesignStatusCapsuleBadge(
                    titleKey: record.workTypeKey,
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
                )
            }
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(record.performedAt, format: Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let odo = record.odometerText {
                    Text(verbatim: odo)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                if let spec = record.specificationSummary, !spec.isEmpty {
                    Text(verbatim: spec)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius))
    }

    /// 部品名タイトルを構築します。
    @ViewBuilder
    private func recordTitle(_ record: AnalysisMaintenanceCarePresentation.RecordItem) -> some View {
        if let key = record.partNameKey {
            Text(LocalizedStringKey(key))
        } else {
            Text(verbatim: record.customPartName)
        }
    }

    /// 余裕段階に応じたアクセント色です。
    private func levelColor(_ level: AnalysisMaintenanceDueLevel) -> Color {
        switch level {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }
}
#endif
