#if os(iOS)
import SwiftUI

/// 駆動・ミッション系に厳密分離された次回設定目安と完了済み整備記録を表示するカードです。
struct IOSDrivetrainAnalysisMaintenanceCard: View {
    /// 駆動・ミッション系の整備統合セクションです。
    let section: AnalysisMaintenanceCarePresentation.DomainSection
    /// 言語判定用の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 次回設定目安および完了済み整備明細を描画します。
    ///
    /// 責務: 他系統を混在させない駆動系整備情報と設定目安までの単純差を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text(LocalizedStringKey(section.titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if section.isEmpty {
                Text(LocalizedStringKey(section.emptyMessageKey))
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                dueSection
                recordSection
            }
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-drivetrain-maintenance-card")
    }

    /// 次回設定目安一覧ブロックです。
    @ViewBuilder
    private var dueSection: some View {
        if !section.dueItems.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.maintenance.due_section_title"))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                ForEach(section.dueItems) { item in
                    dueItemRow(item)
                }
            }
        }
    }

    /// 完了済み整備明細一覧ブロックです。
    @ViewBuilder
    private var recordSection: some View {
        if !section.recordItems.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Divider().overlay(DesignColorTokens.separatorSubtle)
                Text(LocalizedStringKey("analysis.maintenance.records_section_title"))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                ForEach(section.recordItems) { record in
                    recordItemRow(record)
                }
            }
        }
    }

    /// 1 件の次回設定目安行を描画します。
    ///
    /// 責務: 部品名・余裕段階バッジ・客観的な設定目安差文字列を配置します。
    private func dueItemRow(_ item: AnalysisMaintenanceCarePresentation.CareItem) -> some View {
        let levelColor = dueLevelColor(item.level)
        let differenceText = item.localizedDifferenceText(locale: locale)
        return HStack(spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(item.partNameKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: differenceText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            DesignStatusCapsuleBadge(
                titleKey: item.levelKey,
                foregroundColor: levelColor,
                backgroundColor: levelColor.opacity(0.14)
            )
        }
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }

    /// 1 件の完了済み整備明細行を描画します。
    ///
    /// 責務: 部品名・作業種別・実施日・オドメーター・仕様サマリーを整列します。
    private func recordItemRow(_ record: AnalysisMaintenanceCarePresentation.RecordItem) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                recordPartTitle(record)
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                DesignStatusCapsuleBadge(
                    titleKey: record.workTypeKey,
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.12)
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
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 整備記録の部品名称表示を解決します。
    ///
    /// 責務: カタログ部品キーまたは自由入力名を適切に切り替えて表示します。
    @ViewBuilder
    private func recordPartTitle(_ record: AnalysisMaintenanceCarePresentation.RecordItem) -> some View {
        if let partNameKey = record.partNameKey {
            Text(LocalizedStringKey(partNameKey))
        } else {
            Text(verbatim: record.customPartName)
        }
    }

    /// 余裕段階に対応するアクセントカラーを返します。
    ///
    /// 責務: 超過・接近・余裕の 3 段階をデザインシステム準拠色へ写像します。
    private func dueLevelColor(_ level: AnalysisMaintenanceDueLevel) -> Color {
        switch level {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }
}
#endif
