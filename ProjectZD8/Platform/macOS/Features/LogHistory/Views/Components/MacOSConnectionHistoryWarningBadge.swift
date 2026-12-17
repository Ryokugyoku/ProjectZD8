#if os(macOS)
import SwiftUI

/// 中断件数を示す注意バッジです。
struct MacOSConnectionHistoryWarningBadge: View {
    /// 表示する中断件数です。
    let count: Int

    /// 警告三角と件数をカプセル内に並べます。
    ///
    /// 責務: 1 件の中断件数をオレンジ色の注意アイコンと等幅数字を併用した警告バッジへ変換します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            WarningTriangleIcon(size: 11, color: DesignColorTokens.warningPeakOrange)
            Text(count, format: .number)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
        }
        .foregroundStyle(DesignColorTokens.warningPeakOrange)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(
            DesignColorTokens.warningPeakOrange.opacity(0.12),
            in: Capsule(style: DesignRadiusTokens.cornerStyle)
        )
        .accessibilityLabel(Text("history.warning.interrupted"))
        .accessibilityValue(Text(count, format: .number))
    }
}
#endif
