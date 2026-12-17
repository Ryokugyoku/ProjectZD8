#if os(macOS)
import SwiftUI

/// メンテナンス状況の段階を macOS のトークンカラーとシンボルへ写します。
extension MaintenanceDueLevel {
    /// 段階を示す色です。期限超過は赤、近いものはオレンジ、余裕があるものはグリーンにします。
    var macOSColor: Color {
        switch self {
        case .overdue: DesignColorTokens.destructiveRed
        case .soon: DesignColorTokens.warningPeakOrange
        case .ok: DesignColorTokens.connectedGreen
        }
    }

    /// 段階を示すシンボル名です。
    var macOSSymbolName: String {
        switch self {
        case .overdue: "exclamationmark.triangle.fill"
        case .soon: "clock.badge.exclamationmark"
        case .ok: "checkmark.circle"
        }
    }
}
#endif
