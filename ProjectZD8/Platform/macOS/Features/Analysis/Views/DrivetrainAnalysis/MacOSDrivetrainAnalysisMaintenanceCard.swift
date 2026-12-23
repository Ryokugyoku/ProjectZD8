#if os(macOS)
import SwiftUI

/// 駆動・ミッション系に 4 ドメイン分離された次回設定目安と整備履歴を表示するカードです。
struct MacOSDrivetrainAnalysisMaintenanceCard: View {
    /// ドメイン分離済みの整備ケア・履歴セクションです。
    let section: AnalysisMaintenanceCarePresentation.DomainSection
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 整備セクションカードを描画します。
    ///
    /// 責務: 駆動・ミッション領域に属する次回設定目安と完了済み整備記録だけを表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text(LocalizedStringKey(section.titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if section.isEmpty {
                emptyPlaceholder
            } else {
                if !section.dueItems.isEmpty {
                    dueItemsBlock
                }
                if !section.recordItems.isEmpty {
                    recordItemsBlock
                }
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-maintenance-card")
    }

    /// 該当ドメインの整備記録・目安がない場合の表示です。
    private var emptyPlaceholder: some View {
        Text(LocalizedStringKey(section.emptyMessageKey))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 次回設定目安一覧ブロックです。
    private var dueItemsBlock: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.maintenance.due_section_title"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            VStack(spacing: 0) {
                ForEach(Array(section.dueItems.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Divider().overlay(DesignColorTokens.separatorSubtle)
                    }
                    dueItemRow(item)
                }
            }
            .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
        }
    }

    /// 完了済み整備履歴一覧ブロックです。
    private var recordItemsBlock: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey("analysis.maintenance.records_section_title"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            VStack(spacing: 0) {
                ForEach(Array(section.recordItems.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Divider().overlay(DesignColorTokens.separatorSubtle)
                    }
                    recordItemRow(item)
                }
            }
            .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.standard))
        }
    }

    /// 1 件の次回設定目安行を構築します。
    ///
    /// 責務: 部品名・設定目安との単純差・余裕段階バッジを行内に整列表示します。
    private func dueItemRow(_ item: AnalysisMaintenanceCarePresentation.CareItem) -> some View {
        let diffText = item.localizedDifferenceText(locale: locale)
        let badgeColor = dueLevelColor(item.level)
        return HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(item.partNameKey))
                .font(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.xs)
            Text(verbatim: diffText)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            DesignStatusCapsuleBadge(
                titleKey: item.levelKey,
                foregroundColor: badgeColor,
                backgroundColor: badgeColor.opacity(0.14)
            )
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .accessibilityElement(children: .combine)
    }

    /// 1 件の完了済み整備履歴行を構築します。
    ///
    /// 責務: 実施日・部品名・作業種別・オドメーター・仕様サマリーを表示します。
    private func recordItemRow(_ item: AnalysisMaintenanceCarePresentation.RecordItem) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                if let partNameKey = item.partNameKey {
                    Text(LocalizedStringKey(partNameKey))
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                } else {
                    Text(verbatim: item.customPartName)
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(item.workTypeKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    if let spec = item.specificationSummary, !spec.isEmpty {
                        Text(verbatim: "· \(spec)")
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
            }
            Spacer(minLength: DesignSpacingTokens.xs)
            VStack(alignment: .trailing, spacing: 2) {
                Text(item.performedAt, format: Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let odo = item.odometerText {
                    Text(verbatim: odo)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .accessibilityElement(children: .combine)
    }

    /// 余裕段階に対応するアクセントカラーを返します。
    private func dueLevelColor(_ level: AnalysisMaintenanceDueLevel) -> Color {
        switch level {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }
}
#endif
