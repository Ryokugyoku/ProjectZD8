#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone 全体解析ハブの 5 系統 Bento サマリーカード群（2 カラムグリッド＋Push 導線）です。
struct IOSAnalysisHubBentoGrid: View {
    /// 表示順固定の 5 系統サマリーカード一覧です。
    let cards: [AnalysisHubPresentation.SystemCard]

    /// 2 カラムのグリッド構成定義です。
    private var columns: [GridItem] {
        [
            GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
            GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
        ]
    }

    /// セクション見出しと 5 系統の Bento リンクカード群を描画します。
    ///
    /// 責務: 縦画面片手操作向けの 2 カラムレイアウトで第 2 層 5 詳細画面への Push 導線を配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("analysis.hub.systems.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            LazyVGrid(columns: columns, spacing: IOSAnalysisMetrics.gridSpacing) {
                ForEach(cards) { card in
                    NavigationLink(value: IOSAnalysisRoute.from(card.kind)) {
                        systemCardBody(card)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ios-analysis-hub-system-\(card.kind.rawValue)")
                }
            }
        }
    }

    /// 1 系統分の Bento カード中身を構築します。
    ///
    /// 責務: アイコン・スコア・傾向バッジ・注目要約・サンプル数・重みを見やすく整列させます。
    private func systemCardBody(_ card: AnalysisHubPresentation.SystemCard) -> some View {
        let accent = cardAccentColor(for: card)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.xs) {
                Image(systemName: card.symbolName)
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .accessibilityHidden(true)
            }

            Text(LocalizedStringKey(card.titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: card.formattedScore)
                    .designNumericFont(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(card.hasData ? DesignColorTokens.textPrimary : DesignColorTokens.textTertiary)
                DesignStatusCapsuleBadge(
                    titleKey: card.trendLabelKey,
                    foregroundColor: accent,
                    backgroundColor: accent.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
                )
            }

            Text(LocalizedStringKey(card.highlightSummaryKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            HStack(spacing: DesignSpacingTokens.xs) {
                Text(verbatim: "n = \(card.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                Spacer(minLength: 0)
                Text(verbatim: card.weightPercentText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 156, alignment: .topLeading)
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 系統カードの安定傾向に応じたアクセント色を返します。
    private func cardAccentColor(for card: AnalysisHubPresentation.SystemCard) -> Color {
        switch card.trend {
        case .stable: DesignColorTokens.connectedGreen
        case .attentionRecommended: DesignColorTokens.warningPeakOrange
        case .insufficientData: DesignColorTokens.textSecondary
        }
    }
}
#endif
