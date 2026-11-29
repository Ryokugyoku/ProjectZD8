#if os(macOS)
import SwiftUI

/// 傷の修理状態を色へ写します。オレンジは使わず、未修理は赤、修理予定はシアン、修理済みは灰色にします。
extension MaintenanceDamageStatus {
    /// 状態を示す色です。
    var macOSColor: Color {
        switch self {
        case .unrepaired: .red
        case .repairScheduled: .cyan
        case .repaired: .gray
        }
    }
}
#endif
