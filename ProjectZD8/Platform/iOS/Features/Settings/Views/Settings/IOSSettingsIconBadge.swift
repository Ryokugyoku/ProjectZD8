#if os(iOS)
import SwiftUI

/// iOS設定画面の各行先頭に配置する角丸カラーアイコンバッジを描画します。
struct IOSSettingsIconBadge: View {
    /// バッジ中央に表示するSF Symbol名です。
    let systemImage: String

    /// バッジの背景色です。
    let backgroundColor: Color

    /// バッジ内シンボルの前景色です。
    var foregroundColor: Color = .white

    /// Stitch Design System の行アイコンバッジを描画します。
    ///
    /// 責務: 設定行の種別を色とシンボルで直感的に識別できる28pt角丸バッジを提供します。
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: IOSSettingsMetrics.iconBadgeSymbolSize, weight: .semibold))
            .foregroundStyle(foregroundColor)
            .frame(width: IOSSettingsMetrics.iconBadgeSize, height: IOSSettingsMetrics.iconBadgeSize)
            .background(backgroundColor, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
            .accessibilityHidden(true)
    }
}
#endif
