import Foundation
import ZD8Domain

/// 1つの部品に対する作業の履歴を取り出します。
nonisolated enum MaintenancePartHistory: Sendable {
    /// 指定車両・指定部品の明細を新しい順に返します。
    ///
    /// 責務: 削除されていない記録から該当明細を1件ずつ履歴の行へ変換します。
    /// - Parameters:
    ///   - records: 検索対象の記録。
    ///   - vehicleID: 対象の車両。
    ///   - partID: 対象の部品。
    /// - Returns: 実施日時の新しい順の履歴。
    static func entries(
        records: [MaintenanceRecord],
        vehicleID: VehicleID,
        partID: MaintenanceCatalogPartID
    ) -> [MaintenancePartHistoryEntry] {
        records
            .enumerated()
            .filter { $0.element.vehicleID == vehicleID && $0.element.deletedAt == nil && !$0.element.isDamageReport }
            .sorted { lhs, rhs in
                lhs.element.performedAt != rhs.element.performedAt
                    ? lhs.element.performedAt > rhs.element.performedAt
                    : lhs.offset < rhs.offset
            }
            .flatMap { entry in
                entry.element.workItems.filter { $0.partID == partID }.map { item in
                    MaintenancePartHistoryEntry(
                        recordID: entry.element.id,
                        itemID: item.id,
                        performedAt: entry.element.performedAt,
                        odometerKilometers: entry.element.odometerKilometers,
                        workType: item.workType,
                        fieldValues: item.fieldValues
                    )
                }
            }
    }
}
