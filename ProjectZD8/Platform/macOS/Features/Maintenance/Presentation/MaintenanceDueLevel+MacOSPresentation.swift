#if os(macOS)
import SwiftUI

/// メンテナンス状況の段階をmacOSの色とシンボルへ写します。
extension MaintenanceDueLevel {
    /// 段階を示す色です。期限超過は赤、近いものはオレンジ、余裕があるものは控えめにします。
    var macOSColor: Color {
        switch self {
        case .overdue: .red
        case .soon: .orange
        case .ok: .secondary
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
