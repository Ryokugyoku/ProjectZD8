#if os(macOS)
import SwiftUI

/// macOS 全体解析ハブ下部の代表整備ケア目安リストセクションです。
struct MacOSAnalysisHubCareSection: View {
    /// 代表 4 整備ケア目安の純粋表示モデルです。
    let careSummary: AnalysisHubPresentation.MaintenanceCareSummary
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 整備ケア目安の見出し・確認目安件数バッジ・ケア行一覧または空状態を描画します。
    ///
    /// 責務: 設定目安に対する単純差を安全表現（診断・寿命表現排除）で一覧提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if let emptyMessageKey = careSummary.emptyMessageKey {
                Text(LocalizedStringKey(emptyMessageKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(DesignSpacingTokens.md)
                    .background(
                        DesignColorTokens.backgroundGrouped,
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    )
            } else {
                VStack(spacing: DesignSpacingTokens.sm) {
                    ForEach(careSummary.items) { item in
                        careItemRow(item)
                    }
                }
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-hub-care-section")
    }

    /// ケアセクション見出し・総件数・確認目安バッジ行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.hub.maintenance_care.title"), systemImage: "wrench.and.screwdriver")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            Spacer(minLength: 0)

            if careSummary.attentionCount > 0 {
                Text(verbatim: "\(careSummary.attentionCount) / \(careSummary.totalCareItemCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, 2)
                    .background(DesignColorTokens.warningPeakOrange.opacity(0.14), in: Capsule())
            } else if careSummary.totalCareItemCount > 0 {
                Text(verbatim: "\(careSummary.totalCareItemCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, 2)
                    .background(DesignColorTokens.backgroundGrouped, in: Capsule())
            }
        }
    }

    /// 1 件分の整備ケア目安行です。
    ///
    /// 責務: 部品名・余裕段階バッジ・設定目安までの単純差・前回実施日を整列表示します。
    private func careItemRow(_ item: AnalysisMaintenanceCarePresentation.CareItem) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(item.partNameKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: item.localizedDifferenceText(locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            Text(verbatim: item.lastPerformedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)))
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)

            DesignStatusCapsuleBadge(
                titleKey: item.levelKey,
                foregroundColor: dueLevelColor(item.level),
                backgroundColor: dueLevelColor(item.level).opacity(0.14)
            )
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.backgroundGrouped,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
    }

    /// 余裕段階に対応するアクセントカラーです。
    private func dueLevelColor(_ level: AnalysisMaintenanceDueLevel) -> Color {
        switch level {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }
}
#endif
