#if os(macOS)
import SwiftUI

/// 共通の状態バナーのトーンへ macOS のデザインシステム色を付加します。
extension LiveTelemetryStatusBannerTone {
    /// macOS のリアルタイム表示パネルの状態バナーに使うデザインシステムカラーです。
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
