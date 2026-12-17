#if os(iOS)
import SwiftUI

/// 共通の状態バナーのトーンへ iOS のデザインシステム表示色を付加します。
extension LiveTelemetryStatusBannerTone {
    /// iOS のリアルタイム表示パネルの状態バナーに用いる `DesignColorTokens` の色です。
    var color: Color {
        switch self {
        case .active:
            DesignColorTokens.accentCyan
        case .healthy:
            DesignColorTokens.connectedGreen
        case .warning:
            DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
