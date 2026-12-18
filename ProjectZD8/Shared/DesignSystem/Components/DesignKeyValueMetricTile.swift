import SwiftUI

/// 見出し・等幅数字の値・任意の補助バッジを角丸枠内に表示する汎用指標タイル部品です。
///
/// 特定の機能ドメイン知識を持たず、渡された文言キー・数値文字列・強調色のみを描画します。
struct DesignKeyValueMetricTile: View {
    /// 指標名のローカライズキーです。
    let titleKey: String
    /// 整形済みの値文字列です。
    let valueText: String
    /// 見出し横に添えるカプセルバッジのローカライズキーです。不要時は `nil` です。
    let badgeKey: String?
    /// 補助バッジのアクセント色です。
    let badgeColor: Color

    /// 指標タイルを初期化します。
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

    /// 指標タイルを描画します。
    ///
    /// 責務: ラベルと任意バッジの上段・等幅数字の値の下段をグループ背景の角丸カード内に配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                if let badgeKey {
                    DesignStatusCapsuleBadge(
                        titleKey: badgeKey,
                        foregroundColor: badgeColor,
                        backgroundColor: badgeColor.opacity(0.14)
                    )
                }
            }
            Text(verbatim: valueText)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityElement(children: .combine)
    }
}
