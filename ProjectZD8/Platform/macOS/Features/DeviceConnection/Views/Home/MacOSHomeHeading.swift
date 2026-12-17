#if os(macOS)
import SwiftUI

/// 未接続時の macOS ホームの目的を短く示す見出しです。
struct MacOSHomeHeading: View {
    /// 小見出し、題名、説明を縦に並べます。
    ///
    /// 責務: デザインシステムトークンに沿って未接続時ホームの見出しを描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("home.eyebrow")
                .font(DesignTypographyTokens.caption.weight(.bold))
                .tracking(1.6)
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text("home.title")
                .font(DesignTypographyTokens.displayTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("home.subtitle")
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }
}
#endif
