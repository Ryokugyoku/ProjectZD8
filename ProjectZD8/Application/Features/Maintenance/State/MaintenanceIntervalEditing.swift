import Foundation
import ZD8Domain

/// 次回目安の入力値を `MaintenanceInterval` へ変換します。
nonisolated enum MaintenanceIntervalEditing {
    /// 距離と月数から次回目安を作ります。
    ///
    /// 責務: 両方が未入力なら目安なしとして nil を返します。
    /// - Parameters:
    ///   - kilometers: 次回までの距離(km)。
    ///   - months: 次回までの月数。
    /// - Returns: 次回目安。両方 nil なら nil。
    static func interval(kilometers: Double?, months: Int?) -> MaintenanceInterval? {
        guard kilometers != nil || months != nil else { return nil }
        return MaintenanceInterval(kilometers: kilometers, months: months)
    }
}
