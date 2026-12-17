#if os(iOS)
import SwiftUI

/// 統一接続ステータスの意味的色調へ iOS 向けの表示色を付加します。
extension HomeConnectionStatus.Tone {
    /// iOS ホーム画面のステータス表示に用いる `DesignColorTokens` の色です。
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
