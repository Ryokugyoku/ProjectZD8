#if os(iOS)
import SwiftUI

/// メンテナンス状況の段階へ iPhone の表示色を付加します。
extension MaintenanceDueLevel {
    /// 段階を示す色です。期限超過は赤、期限が近いものはオレンジ、余裕ありはグリーンです。
    var color: Color {
        switch self {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }
}
#endif
