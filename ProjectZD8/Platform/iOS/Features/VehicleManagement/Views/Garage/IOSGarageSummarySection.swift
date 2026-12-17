#if os(iOS)
import SwiftUI

/// ガレージ上部に登録車両数と総走行ログ数を 2 列のコンパクトカードで表示します。
struct IOSGarageSummarySection: View {
    /// 集計済みのガレージ全体指標です。
    let metrics: GaragePresentationContent.SummaryMetrics

    /// 登録車両数と総走行ログ数を横並び 2 列カードとして描画します。
    ///
    /// 責務: 車両管理の全体量を等幅数字の Apple HIG 準拠サマリーカードへ変換します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            summaryCard(
                titleKey: "garage.summary.vehicles",
                value: metrics.vehicleCount,
                unitKey: "garage.summary.unit_vehicles"
            )
            summaryCard(
                titleKey: "garage.summary.sessions",
                value: metrics.totalSessionCount,
                unitKey: "garage.summary.unit_sessions"
            )
        }
    }

    /// 1 件の集計項目を情報カードとして構築します。
    ///
    /// 責務: 見出し・等幅 KPI 数値・単位ラベルを 1 枚の `contentCard` に整列します。
    /// - Parameters:
    ///   - titleKey: 集計項目の見出しキー。
    ///   - value: 表示する整数値。
    ///   - unitKey: 数値に添える単位のローカライズキー。
    /// - Returns: サマリーカードビュー。
    private func summaryCard(
        titleKey: LocalizedStringKey,
        value: Int,
        unitKey: LocalizedStringKey
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(titleKey)
                .font(DesignTypographyTokens.footnote.weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(value, format: .number)
                    .designNumericFont(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(unitKey)
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityElement(children: .combine)
    }
}
#endif
