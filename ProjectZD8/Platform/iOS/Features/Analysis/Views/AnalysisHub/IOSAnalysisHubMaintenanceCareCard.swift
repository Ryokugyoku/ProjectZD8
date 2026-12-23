#if os(iOS)
import SwiftUI

/// iPhone 全体解析ハブ下部の代表 4 整備ケア目安サマリーカードです。
struct IOSAnalysisHubMaintenanceCareCard: View {
    /// 代表整備ケア目安の表示モデルです。
    let summary: AnalysisHubPresentation.MaintenanceCareSummary
    /// 環境ロケールです。
    @Environment(\.locale) private var locale

    /// 代表 4 整備ケア目安または空状態メッセージを描画します。
    ///
    /// 責務: 設定目安までの単純差表示を用いて最大 4 件のケア項目を客観表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            if summary.items.isEmpty {
                Text(LocalizedStringKey(summary.emptyMessageKey ?? "analysis.hub.maintenance_care.empty"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                    ForEach(summary.items) { item in
                        careRow(item)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-analysis-hub-maintenance-care")
    }

    /// 見出しと総件数・確認目安件数バッジの上段行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("analysis.hub.maintenance_care.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            if summary.totalCareItemCount > 0 {
                Text(verbatim: "\(summary.attentionCount)/\(summary.totalCareItemCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 1 件の整備ケア目安行を構築します。
    ///
    /// 責務: 部品名・余裕段階バッジ・設定目安との単純差を 1 行に整列します。
    private func careRow(_ item: AnalysisMaintenanceCarePresentation.CareItem) -> some View {
        let color = levelColor(item.level)
        let diffText = item.localizedDifferenceText(locale: locale)
        return HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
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

    /// 余裕段階に応じた強調色を返します。
    private func levelColor(_ level: AnalysisMaintenanceDueLevel) -> Color {
        switch level {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }
}
#endif
