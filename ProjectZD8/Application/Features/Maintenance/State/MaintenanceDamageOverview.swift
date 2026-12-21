import Foundation
import ZD8Domain

/// 車の図に出す、未修理の傷の印を集めます。
nonisolated enum MaintenanceDamageOverview: Sendable {
    /// 指定車両の未修理の傷を場所ごとの印にして返します。
    ///
    /// 責務: 削除されていない損傷の記録のうち修理済みでないものを、発見日時の新しい順・場所の順に並べます。
    /// - Parameters:
    ///   - records: 全記録。
    ///   - vehicleID: 対象の車両。
    /// - Returns: 場所ごとの印。
    static func unrepaired(records: [MaintenanceRecord], vehicleID: VehicleID) -> [MaintenanceDamageMarker] {
        records
            .enumerated()
            .filter { $0.element.vehicleID == vehicleID && $0.element.deletedAt == nil }
            .filter { ($0.element.damage?.status ?? .repaired) != .repaired }
            .sorted { lhs, rhs in
                lhs.element.performedAt != rhs.element.performedAt
                    ? lhs.element.performedAt > rhs.element.performedAt
                    : lhs.offset < rhs.offset
            }
            .flatMap { entry in
                (entry.element.damage?.locations ?? []).map { location in
                    MaintenanceDamageMarker(
                        recordID: entry.element.id,
                        location: location,
                        kind: entry.element.damage?.kind,
                        discoveredAt: entry.element.performedAt
                    )
                }
            }
    }
}
