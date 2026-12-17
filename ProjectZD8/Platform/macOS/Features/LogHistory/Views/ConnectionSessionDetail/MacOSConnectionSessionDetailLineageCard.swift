#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、Raw ログが派生値から独立していることを示します。
struct MacOSConnectionSessionDetailLineageCard: View {
    /// 分岐のアイコンと、来歴の見出し・本文を描画します。
    ///
    /// 責務: Raw ログの来歴の説明を Design System カードとして描画します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "arrow.triangle.branch")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("history.training.lineage.title")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("history.training.lineage.body")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }
}
#endif
