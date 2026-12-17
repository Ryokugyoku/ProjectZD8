#if os(macOS)
import SwiftUI

/// セッション行に並べる Raw 保管状態（iCloud 転送またはローカル保存）のバッジです。
struct MacOSConnectionHistoryVehicleSessionsRawStatusBadge: View {
    /// Application が状態から導出したバッジ内容です。
    let badge: ConnectionHistoryRawStatusBadge

    /// アイコン、文言、トーン色のラベルを描画します。
    ///
    /// 責務: 1 件のバッジ内容を Design System トークン色付きラベルへ変換します。
    var body: some View {
        Label(LocalizedStringKey(badge.titleKey), systemImage: badge.systemImage)
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(badge.tone.designColor)
    }
}
#endif
