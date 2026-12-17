#if os(macOS)
import SwiftUI

/// 統一接続ステータスの意味的色調へ macOS のデザインシステム色を付加します。
extension HomeConnectionStatus.Tone {
    /// ステータス表示の前景色・ドット色に用いるデザインシステムカラーです。
    var color: Color {
        switch self {
        case .connected:
            DesignColorTokens.connectedGreen
        case .accent:
            DesignColorTokens.accentCyan
        case .warning:
            DesignColorTokens.warningPeakOrange
        case .neutral:
            DesignColorTokens.textSecondary
        }
    }
}
#endif
