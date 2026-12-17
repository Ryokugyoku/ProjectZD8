#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、実在する LogHistory 指標 1 件をカードとして表示します。
struct MacOSConnectionSessionDetailStatusCard: View {
    /// 指標の見出しのローカライズキーです。
    let titleKey: LocalizedStringKey
    /// 強調表示する値です。
    let value: String
    /// 値を補足する短い文字列です。
    let caption: String
    /// 指標の概念を示す SF Symbol です。
    let systemImage: String
    /// 指標のアクセント色です。
    let color: Color

    /// 見出し、値、補足を縦に並べた、同じ高さで並べられるカードを描画します。
    ///
    /// 責務: 1 件の指標を見出し、等幅数値の値、補足、アイコンを持つ Design System カードへ変換します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text(titleKey)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: systemImage)
                    .font(DesignTypographyTokens.callout)
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
            }

            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text(verbatim: caption)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }
}
#endif
