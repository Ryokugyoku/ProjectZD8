#if os(macOS)
import SwiftUI

/// macOS 熱マネジメント解析画面専用の「熱マネジメント系整備記録・次回設定目安」セクションカードです。
struct MacOSThermalAnalysisMaintenanceCard: View {
    /// `.thermalManagement` ドメインへ厳密分離された整備表示データです。
    let section: AnalysisMaintenanceCarePresentation.DomainSection
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 熱マネジメント系に属する設定目安と作業履歴を描画します。
    ///
    /// 責務: クーラント・サーモスタット・ラジエーター等の熱系整備項目だけを分離表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Label(LocalizedStringKey(section.titleKey), systemImage: "wrench.and.screwdriver")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if section.isEmpty {
                emptyBox
            } else {
                contentLists
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-thermal-maintenance-card")
    }

    /// 項目不在時の案内ボックスです。
    private var emptyBox: some View {
        Text(LocalizedStringKey(section.emptyMessageKey))
            .font(DesignTypographyTokens.subheadline)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                DesignColorTokens.backgroundGrouped,
                in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
            )
    }

    /// 設定目安一覧と完了済み履歴一覧の縦積みセクションです。
    private var contentLists: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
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
            if !section.recordItems.isEmpty {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey("analysis.maintenance.records_section_title"))
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    ForEach(section.recordItems) { record in
                        historyRecordRow(record)
                    }
                }
            }
        }
    }

    /// 次回設定目安 1 件の行です。
    private func dueItemRow(_ item: AnalysisMaintenanceCarePresentation.CareItem) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(item.partNameKey))
                    .font(DesignTypographyTokens.subheadline.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: item.localizedDifferenceText(locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            DesignStatusCapsuleBadge(
                titleKey: item.levelKey,
                foregroundColor: levelAccentColor(item.level),
                backgroundColor: levelAccentColor(item.level).opacity(0.14)
            )
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.backgroundGrouped,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
    }

    /// 完了済み整備履歴 1 件の行です。
    private func historyRecordRow(_ record: AnalysisMaintenanceCarePresentation.RecordItem) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                if let partKey = record.partNameKey {
                    Text(LocalizedStringKey(partKey))
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                } else {
                    Text(verbatim: record.customPartName)
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                Text(LocalizedStringKey(record.workTypeKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(record.performedAt, format: Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let odo = record.odometerText {
                    Text(verbatim: odo)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.backgroundGrouped,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
    }

    /// 余裕段階に応じたカラーです。
    private func levelAccentColor(_ level: AnalysisMaintenanceDueLevel) -> Color {
        switch level {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }
}
#endif
