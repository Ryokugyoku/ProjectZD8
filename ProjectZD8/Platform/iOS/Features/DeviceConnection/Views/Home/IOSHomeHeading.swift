#if os(iOS)
import SwiftUI

/// 未接続時のホームの目的を簡潔に示す見出しです。
struct IOSHomeHeading: View {
    /// 小見出し、題名、補助説明を簡潔な縦余白で並べます。
    ///
    /// 責務: ラージナビゲーションタイトルの下で重複なく案内見出しを描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("home.eyebrow")
                .font(DesignTypographyTokens.caption.weight(.bold))
                .tracking(1.1)
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text("home.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("home.subtitle")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif
