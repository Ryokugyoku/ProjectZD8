#if os(macOS)
import SwiftUI

/// macOS 全体解析ハブの 5 系統 Bento カードを適応グリッド配置するセクションです。
struct MacOSAnalysisHubSystemGrid: View {
    /// 表示順固定の 5 系統カード配列です。
    let cards: [AnalysisHubPresentation.SystemCard]

    /// セクション見出しと 5 系統 Bento グリッドを描画します。
    ///
    /// 責務: ウインドウ幅に応じた 2〜3 カラム適応グリッドで各系統カードを整列します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("analysis.hub.systems.section_title"))
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            LazyVGrid(
                columns: [
                    GridItem(
                        .adaptive(minimum: MacOSAnalysisMetrics.bentoMinCardWidth),
                        spacing: MacOSAnalysisMetrics.gridSpacing
                    )
                ],
                spacing: MacOSAnalysisMetrics.gridSpacing
            ) {
                ForEach(cards) { card in
                    MacOSAnalysisHubSystemCard(card: card)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-hub-system-grid")
    }
}
#endif
