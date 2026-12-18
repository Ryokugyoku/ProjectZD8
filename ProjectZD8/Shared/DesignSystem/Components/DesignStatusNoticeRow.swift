import SwiftUI

/// アイコン・太字見出し・補足理由を縦に並べて状態通知を示す汎用行部品です。
///
/// 特定の機能ドメイン知識を持たず、渡されたシンボル・配色・ローカライズキーのみを描画します。
struct DesignStatusNoticeRow: View {
    /// 左上に表示する SF Symbols 名です。
    let systemImage: String
    /// シンボルの色です。
    let iconColor: Color
    /// 通知見出しのローカライズキーです。
    let titleKey: String
    /// 詳細説明のローカライズキーです。
    let messageKey: String

    /// 状態通知行を描画します。
    ///
    /// 責務: 装飾アイコンの横に、折り返し可能な見出しと補足説明を配置します。
    var body: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: systemImage)
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(messageKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
