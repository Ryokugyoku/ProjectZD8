#if os(iOS)
import SwiftUI

/// iOS AppShell全体に共通するシステム背景を描画します。
///
/// Apple HIG の Content Layer 基準に従い、システム外観（Light / Dark）に追従する背景トークンのみを使用します。
struct IOSAppShellBackground: View {
    /// Content Layer 用のシステム背景色を描画します。
    ///
    /// 責務: iOS AppShellの背面へライト／ダーク両対応のシステム背景を提供します。
    var body: some View {
        DesignColorTokens.backgroundPrimary
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}
#endif
