#if os(iOS)
import SwiftUI

/// 接続履歴の集計値を短い見出し付きで示す要約ピルです。
struct IOSConnectionHistorySummaryPill: View {
    /// 表示値です。
    let value: String
    /// 値の意味を示すローカライズキーです。
    let titleKey: LocalizedStringKey
    /// 値の表示色です。
    let color: Color

    /// 値と見出しを横に並べたピルを描画します。
    ///
    /// 責務: 1件の集計値を等幅数字と見出しの要約ピルへ配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(color)
            Text(titleKey)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(DesignColorTokens.backgroundSecondary, in: Capsule())
    }
}
#endif
