import SwiftUI

/// アイコン・補足説明文言・右端の等幅件数を 1 行に並べる汎用メタ情報フッター部品です。
///
/// 特定の機能ドメイン知識を持たず、渡されたシンボル・文言キー・件数のみを描画します。
struct DesignIconCountFooter: View {
    /// 左端に表示する SF Symbols 名です。
    let systemImage: String
    /// 説明文言のローカライズキーです。
    let titleKey: String
    /// 右端に表示する件数です。
    let count: Int

    /// メタ情報フッターを描画します。
    ///
    /// 責務: シアン色の装飾アイコン・説明文言・右寄せの等幅数字件数を横並びに配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: systemImage)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: 0)
            Text(verbatim: "\(count)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }
}
