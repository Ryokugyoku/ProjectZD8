#if os(iOS)
import SwiftUI

/// 中断件数を色とシンボルで示す注意バッジです。履歴一覧と車両別一覧で使います。
struct IOSConnectionHistoryWarningBadge: View {
    /// 表示する中断件数です。
    let count: Int

    /// 警告アイコンと件数を並べたバッジを描画します。
    ///
    /// 責務: 1件の中断件数を色とシンボルを併用した警告へ配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            WarningTriangleIcon(size: 11)
            Text(count, format: .number)
                .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
        }
        .foregroundStyle(DesignColorTokens.warningPeakOrange)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.12), in: Capsule())
        .accessibilityLabel(Text("history.warning.interrupted"))
        .accessibilityValue(Text(count, format: .number))
    }
}
#endif
