#if os(iOS)
import SwiftUI

/// リアルタイム表示パネルの区画見出しです。
struct IOSLiveTelemetryPanelSectionHeader: View {
    /// 見出しのローカライズキーです。
    let titleKey: String
    /// 見出しを補助する SF Symbol 名です。
    let symbol: String

    /// 記号付きの見出しをデザインシステムタイポグラフィで描画します。
    ///
    /// 責務: 1件の見出しキーと記号を Apple HIG 準拠のセクション見出しとして描画します。
    var body: some View {
        Label {
            Text(LocalizedStringKey(titleKey))
                .foregroundStyle(DesignColorTokens.textPrimary)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(DesignColorTokens.accentCyan)
        }
        .font(DesignTypographyTokens.sectionTitle)
        .accessibilityAddTraits(.isHeader)
    }
}
#endif
