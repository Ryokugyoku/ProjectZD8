#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 全体解析ハブの Bento グリッドに配置する 1 系統分のサマリーカードです。
struct MacOSAnalysisHubSystemCard: View {
    /// 系統サマリーカードの純粋表示データです。
    let card: AnalysisHubPresentation.SystemCard

    /// `NavigationLink` で第 2 層詳細画面へ遷移する Bento カードを描画します。
    ///
    /// 責務: 系統アイコン・名称・スコア・傾向バッジ・注目要約・サンプル数・重みを表示します。
    var body: some View {
        NavigationLink(value: MacOSAnalysisRoute(systemKind: card.kind)) {
            cardContent
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("macos-analysis-hub-system-card-\(card.kind.rawValue)")
    }

    /// カード内部レイアウトです。
    private var cardContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            scoreRow
            Text(LocalizedStringKey(card.highlightSummaryKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            footerRow
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, minHeight: 164, alignment: .topLeading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// 系統アイコン・タイトル・右端遷移シェブロン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: card.symbolName)
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 24)
                .accessibilityHidden(true)

            Text(LocalizedStringKey(card.titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textTertiary)
                .accessibilityHidden(true)
        }
    }

    /// 系統スコア数値と安定傾向カプセルバッジ行です。
    private var scoreRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
            Text(verbatim: card.formattedScore)
                .designNumericFont(DesignTypographyTokens.kpiValue)
                .foregroundStyle(card.hasData ? DesignColorTokens.textPrimary : DesignColorTokens.textTertiary)
            Text(verbatim: "/ 100")
                .designNumericFont(DesignTypographyTokens.kpiUnit)
                .foregroundStyle(DesignColorTokens.textTertiary)

            Spacer(minLength: 0)

            DesignStatusCapsuleBadge(
                titleKey: card.trendLabelKey,
                foregroundColor: trendColor,
                backgroundColor: trendColor.opacity(0.14)
            )
        }
    }

    /// サンプル数・注目件数・重みパーセントのフッター行です。
    private var footerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(verbatim: "n = \(card.sampleCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)

            if card.attentionTopicCount > 0 {
                HStack(spacing: 2) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(DesignTypographyTokens.caption)
                    Text(verbatim: "\(card.attentionTopicCount)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                }
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
            }

            Spacer(minLength: 0)

            Text(verbatim: card.weightPercentText)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
        }
    }

    /// 系統別の安定傾向に対応する色です。
    private var trendColor: Color {
        switch card.trend {
        case .stable: DesignColorTokens.connectedGreen
        case .attentionRecommended: DesignColorTokens.warningPeakOrange
        case .insufficientData: DesignColorTokens.textTertiary
        }
    }
}
#endif
