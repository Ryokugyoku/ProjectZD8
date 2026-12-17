#if os(iOS)
import SwiftUI

/// 日時を短い見出しとともに示す、履歴カード用の表示です。
struct IOSConnectionHistoryLabeledDate: View {
    /// 日時の意味を示すローカライズキーです。
    let titleKey: LocalizedStringKey
    /// 表示する日時です。
    let date: Date

    /// 見出しと日時を縦に並べます。
    ///
    /// 責務: 1件の日時を履歴カード用の見出し付き表示へ配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(titleKey)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textTertiary)
            Text(date, format: .dateTime.month().day().hour().minute())
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }
}
#endif
