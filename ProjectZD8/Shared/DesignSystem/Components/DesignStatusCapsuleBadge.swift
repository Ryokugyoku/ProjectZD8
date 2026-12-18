import SwiftUI

/// 任意のアイコン・ローカライズ見出し・配色を持つ汎用カプセルバッジ部品です。
///
/// 特定の機能ドメイン知識を持たず、デザインシステムの配色とタイポグラフィだけを適用します。
struct DesignStatusCapsuleBadge: View {
    /// バッジに表示する文言のローカライズキーです。
    let titleKey: String
    /// 任意の先頭 SF Symbols 名です。`nil` 時はアイコンを省略します。
    let systemImage: String?
    /// アイコンの色です。`nil` 時は `foregroundColor` を使用します。
    let symbolColor: Color?
    /// 文字色です。
    let foregroundColor: Color
    /// カプセル背景色です。
    let backgroundColor: Color
    /// 横方向の内側余白です。
    let horizontalPadding: CGFloat
    /// 縦方向の内側余白です。
    let verticalPadding: CGFloat

    /// 汎用カプセルバッジを生成します。
    ///
    /// 責務: 表示文言・任意アイコン・配色・内側余白を保持します。
    init(
        titleKey: String,
        systemImage: String? = nil,
        symbolColor: Color? = nil,
        foregroundColor: Color,
        backgroundColor: Color,
        horizontalPadding: CGFloat = DesignSpacingTokens.xs,
        verticalPadding: CGFloat = 2
    ) {
        self.titleKey = titleKey
        self.systemImage = systemImage
        self.symbolColor = symbolColor
        self.foregroundColor = foregroundColor
        self.backgroundColor = backgroundColor
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }

    /// カプセルバッジを描画します。
    ///
    /// 責務: 任意アイコンと文言を横並びにし、カプセル形状の背景で包みます。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            if let systemImage, !systemImage.isEmpty {
                Image(systemName: systemImage)
                    .foregroundStyle(symbolColor ?? foregroundColor)
                    .accessibilityHidden(true)
            }
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(foregroundColor)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background(backgroundColor, in: Capsule())
    }
}
