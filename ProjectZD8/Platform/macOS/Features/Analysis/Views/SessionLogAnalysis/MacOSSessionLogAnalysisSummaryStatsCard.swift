#if os(macOS)
import SwiftUI

/// macOS の右 Inspector 内に表示する、取得済み PID 系列の最大値・平均値統計カードです。
///
/// 未取得の指標は 0 埋めせず、取得済みの項目のみを等幅数字で並べます。
struct MacOSSessionLogAnalysisSummaryStatsCard: View {
    /// 表示する代表統計項目群です。
    let stats: SessionAnalysisSummaryStats
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 統計サマリーカードを描画します。
    ///
    /// 責務: 代表統計の見出しと各指標行（高温目安到達時のみオレンジ強調）を描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("analysis.summary_stats.title")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            VStack(spacing: 0) {
                ForEach(Array(stats.items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        Rectangle()
                            .fill(DesignColorTokens.separatorSubtle)
                            .frame(height: 1)
                    }
                    statRow(item)
                }
            }
            .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-summary-stats")
    }

    /// 1 件の代表統計項目を描画します。
    ///
    /// 責務: 指標見出しキーと現在ロケール整形済みの等幅数値を左右に配置します。
    /// - Parameter item: 表示対象の統計項目。
    /// - Returns: 統計 1 行の View。
    private func statRow(_ item: SessionAnalysisSummaryStats.Item) -> some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        return HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(item.titleKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignSpacingTokens.sm)
            Text(verbatim: formatter.measurementText(item.value, unit: item.unit))
                .designNumericFont(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(
                    item.isHighlightedPeak
                        ? DesignColorTokens.warningPeakOrange
                        : DesignColorTokens.textPrimary
                )
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .accessibilityElement(children: .combine)
    }
}
#endif
