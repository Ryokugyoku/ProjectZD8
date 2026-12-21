import Foundation
import ZD8Domain

/// 損傷の内容の編集操作です。
nonisolated enum MaintenanceDamageEditing: Sendable {
    /// 場所の選択を入り切りします。
    ///
    /// 責務: 選ばれていれば外し、なければ末尾に足します。
    /// - Parameters:
    ///   - report: 元の損傷の内容。
    ///   - location: 入り切りする場所。
    /// - Returns: 更新後の損傷の内容。
    static func toggled(_ report: MaintenanceDamageReport, location: MaintenanceDamageLocation) -> MaintenanceDamageReport {
        var result = report
        if let index = result.locations.firstIndex(of: location) {
            result.locations.remove(at: index)
        } else {
            result.locations.append(location)
        }
        return result
    }
}
