#if os(macOS)
import SwiftUI

/// PID 説明を見出しと 4 項目で示すポップオーバーの中身です。
struct MacOSLiveTelemetryPanelHelpPopover: View {
    /// ポップオーバーの固定幅（pt）です。
    private static let popoverWidth: CGFloat = 360

    /// 表示する PID 説明の内容です。
    let content: LiveTelemetryPIDHelpContent

    /// PID 名称と、概要・高値時・低値時・相関の 4 項目を縦に並べます。
    ///
    /// 責務: 1件の PID 説明内容をポップオーバー用の縦並びへ描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text(LocalizedStringKey(content.titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            ForEach(content.rows) { row in
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(row.titleKey))
                        .font(DesignTypographyTokens.caption.weight(.bold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(LocalizedStringKey(row.bodyKey))
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(width: Self.popoverWidth)
    }
}
#endif
