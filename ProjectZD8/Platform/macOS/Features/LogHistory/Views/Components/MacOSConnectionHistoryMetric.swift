#if os(macOS)
import SwiftUI

/// 車両別ヘッダーやサマリーに並べる短い集計列です。
struct MacOSConnectionHistoryMetric: View {
    /// 表示値です。
    let value: String
    /// 値の意味を示すローカライズキーです。
    let titleKey: LocalizedStringKey
    /// 値の強調色です。既定は第 1 階層ラベルカラーです。
    var valueColor: Color = DesignColorTokens.textPrimary

    /// 値と見出しを縦に並べます。
    ///
    /// 責務: 1 件の文字列集計値を等幅数字の値と見出しを含む集計列へ変換します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(valueColor)
                .lineLimit(1)
            Text(titleKey)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
        }
        .frame(minWidth: 72, alignment: .leading)
    }
}
#endif
