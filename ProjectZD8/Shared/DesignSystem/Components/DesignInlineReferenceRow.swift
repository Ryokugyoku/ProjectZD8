import SwiftUI

/// 補助見出し・等幅数字の参考値・任意の強調バッジを 1 行に並べる汎用インライン参考値行です。
///
/// 特定の機能ドメイン知識を持たず、渡された文言キー・値・バッジのみを描画します。
struct DesignInlineReferenceRow: View {
    /// 参考項目名のローカライズキーです。
    let titleKey: String
    /// 整形済みの参考値文字列です。
    let valueText: String
    /// 右端に添えるカプセルバッジのローカライズキーです。不要時は `nil` です。
    let badgeKey: String?
    /// 補助バッジのアクセント色です。
    let badgeColor: Color

    /// インライン参考値行を初期化します。
    ///
    /// 責務: 見出しキー・値文字列・任意の補助バッジ設定を保持します。
    init(
        titleKey: String,
        valueText: String,
        badgeKey: String? = nil,
        badgeColor: Color = DesignColorTokens.connectedGreen
    ) {
        self.titleKey = titleKey
        self.valueText = valueText
        self.badgeKey = badgeKey
        self.badgeColor = badgeColor
    }

    /// 参考値行を描画します。
    ///
    /// 責務: 見出し・等幅数字の値・任意のバッジを 1 つのアクセシビリティ要素として横並びに配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: valueText)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            if let badgeKey {
                DesignStatusCapsuleBadge(
                    titleKey: badgeKey,
                    foregroundColor: badgeColor,
                    backgroundColor: badgeColor.opacity(0.14)
                )
            }
        }
        .accessibilityElement(children: .combine)
    }
}
