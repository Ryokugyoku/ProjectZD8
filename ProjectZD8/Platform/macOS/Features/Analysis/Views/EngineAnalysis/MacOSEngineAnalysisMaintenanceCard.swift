#if os(macOS)
import SwiftUI

/// macOS エンジン解析画面専用の「エンジン系整備記録・次回設定目安」セクションカードです。
struct MacOSEngineAnalysisMaintenanceCard: View {
    /// `.engine` ドメインへ厳密分離された整備表示データです。
    let section: AnalysisMaintenanceCarePresentation.DomainSection
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// エンジン系に属する次回設定目安と完了済み作業履歴を描画します。
    ///
    /// 責務: 4 ドメイン分離規則に基づき、エンジン関連の整備項目だけを客観表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Label(LocalizedStringKey(section.titleKey), systemImage: "wrench.and.screwdriver")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if section.isEmpty {
                Text(LocalizedStringKey(section.emptyMessageKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(DesignSpacingTokens.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        DesignColorTokens.backgroundGrouped,
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    )
            } else {
                dueItemsBlock
                recordsBlock
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-engine-maintenance-card")
    }

    /// エンジン系次回設定目安ブロックです。
    @ViewBuilder
    private var dueItemsBlock: some View {
        if !section.dueItems.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey("analysis.maintenance.due_section_title"))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                ForEach(section.dueItems) { item in
                    HStack(spacing: DesignSpacingTokens.sm) {
                        Text(LocalizedStringKey(item.partNameKey))
                            .font(DesignTypographyTokens.subheadline.weight(.medium))
                            .foregroundStyle(DesignColorTokens.textPrimary)
                        Spacer(minLength: 0)
                        Text(verbatim: item.localizedDifferenceText(locale: locale))
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                        DesignStatusCapsuleBadge(
                            titleKey: item.levelKey,
                            foregroundColor: dueColor(item.level),
                            backgroundColor: dueColor(item.level).opacity(0.14)
                        )
                    }
                    .padding(DesignSpacingTokens.sm)
                    .background(
                        DesignColorTokens.backgroundGrouped,
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    )
                }
            }
        }
    }

    /// エンジン系完了済み整備履歴ブロックです。
    @ViewBuilder
    private var recordsBlock: some View {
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

    /// 完了済み整備作業 1 行の描画です。
    ///
    /// 責務: 部品名・作業種別・仕様・実施日・オドメーターを等幅数字で整列表示します。
    private func recordRow(_ record: AnalysisMaintenanceCarePresentation.RecordItem) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignSpacingTokens.xs) {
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
                if let spec = record.specificationSummary, !spec.isEmpty {
                    Text(verbatim: spec)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
            }
            Spacer(minLength: DesignSpacingTokens.sm)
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

    /// 余裕段階に対応するカラーです。
    private func dueColor(_ level: AnalysisMaintenanceDueLevel) -> Color {
        switch level {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }
}
#endif
