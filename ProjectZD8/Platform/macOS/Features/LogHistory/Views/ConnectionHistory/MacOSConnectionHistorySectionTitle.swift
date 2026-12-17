#if os(macOS)
import SwiftUI

/// 接続履歴のセクション見出しです。
struct MacOSConnectionHistorySectionTitle: View {
    /// 見出しのローカライズキーです。
    let titleKey: LocalizedStringKey
    /// 見出しを補助する SF Symbol 名です。
    let systemImage: String

    /// シンボル付きの見出しを描画します。
    ///
    /// 責務: 1 件の見出しキーとシンボルを履歴セクション見出しへ変換します。
    var body: some View {
        Label(titleKey, systemImage: systemImage)
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.textSecondary)
            .padding(.horizontal, DesignSpacingTokens.xs)
    }
}
#endif
