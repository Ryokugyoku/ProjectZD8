import Foundation
import ZD8Domain

/// 整備入力を始めるための入口の種類です。
nonisolated enum MaintenanceEntryRequest: Equatable, Sendable {
    /// 定番または最近の作業から始めます。
    case shortcut(MaintenanceEntryShortcut)
    /// 部品と作業の型を指定して始めます。
    case part(MaintenanceCatalogPartID, MaintenanceWorkType)
    /// 部品を決めずに自由に記録します。
    case freeform
    /// 外装の傷・損傷の記録を始めます。
    case damage
}
