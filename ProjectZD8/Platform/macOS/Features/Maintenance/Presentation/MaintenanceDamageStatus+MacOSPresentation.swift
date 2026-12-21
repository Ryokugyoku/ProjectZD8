#if os(macOS)
import SwiftUI
import ZD8Domain

/// 傷の修理状態を色へ写します。未修理は赤、修理予定はシアン、修理済みは第2階層ラベル色にします。
extension MaintenanceDamageStatus {
    /// 状態を示す色です。
    var macOSColor: Color {
        switch self {
        case .unrepaired: DesignColorTokens.destructiveRed
        case .repairScheduled: DesignColorTokens.accentCyan
        case .repaired: DesignColorTokens.textSecondary
        }
    }
}
#endif
