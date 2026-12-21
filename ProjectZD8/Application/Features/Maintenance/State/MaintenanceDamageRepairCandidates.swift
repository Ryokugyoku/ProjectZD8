import Foundation
import ZD8Domain

/// 傷の修理として結びつけられる整備記録の候補を選びます。
nonisolated enum MaintenanceDamageRepairCandidates: Sendable {
    /// 指定車両の損傷でない記録を新しい順に返します。
    ///
    /// 責務: 削除されていない通常の記録だけを実施日時の新しい順に並べ、編集中の記録を除きます。
    /// - Parameters:
    ///   - records: 全記録。
    ///   - vehicleID: 対象の車両。
    ///   - excluding: 除く記録のID。編集中の記録です。
    /// - Returns: 実施日時の新しい順の記録。
    static func records(
        records: [MaintenanceRecord],
        vehicleID: VehicleID,
        excluding excludedID: MaintenanceRecordID?
    ) -> [MaintenanceRecord] {
        records
            .enumerated()
            .filter { entry in
                entry.element.vehicleID == vehicleID && entry.element.deletedAt == nil
                    && !entry.element.isDamageReport && entry.element.id != excludedID
            }
            .sorted { lhs, rhs in
                lhs.element.performedAt != rhs.element.performedAt
                    ? lhs.element.performedAt > rhs.element.performedAt
                    : lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}
