import Foundation
import ZD8Domain

/// 定番の作業と、最近行った作業の入口を提供します。
nonisolated enum MaintenanceEntryShortcuts: Sendable {
    /// 定番の入口です。すべて定期交換の明細です。
    static let standard: [MaintenanceEntryShortcut] = [
        make("oil_change", ["engine.lubrication.engine_oil"]),
        make("oil_and_filter", ["engine.lubrication.engine_oil", "engine.lubrication.oil_filter"]),
        make("tires", ["chassis.wheels.tires"]),
        make("brake_pads", ["brakes.friction.brake_pads"]),
        make("battery", ["electrical.power.battery"]),
        make("wipers", ["body.exterior.wipers"]),
        make("coolant", ["engine.cooling.coolant"]),
        make("spark_plugs", ["engine.ignition.spark_plugs"]),
        make("air_filter", ["engine.intake.air_filter"]),
        make("brake_fluid", ["brakes.hydraulics.fluid"])
    ]

    /// 指定車両で最近行った (部品, 作業の型) を重ならないように最大 `limit` 件返します。
    ///
    /// 責務: 削除されていない記録を実施日時の新しい順に見て、部品つきの明細から入口を作ります。
    /// - Parameters:
    ///   - records: 検索対象の記録。
    ///   - vehicleID: 対象の車両。
    ///   - catalog: 部品の表示名キーを引くカタログ。
    ///   - limit: 返す最大件数。
    /// - Returns: 新しい順の入口。
    static func recent(
        records: [MaintenanceRecord],
        vehicleID: VehicleID,
        catalog: MaintenanceCatalog,
        limit: Int
    ) -> [MaintenanceEntryShortcut] {
        guard limit > 0 else { return [] }
        let newestFirst = records
            .enumerated()
            .filter { $0.element.vehicleID == vehicleID && $0.element.deletedAt == nil && !$0.element.isDamageReport }
            .sorted { lhs, rhs in
                lhs.element.performedAt != rhs.element.performedAt
                    ? lhs.element.performedAt > rhs.element.performedAt
                    : lhs.offset < rhs.offset
            }
        var result: [MaintenanceEntryShortcut] = []
        for item in newestFirst.flatMap(\.element.workItems) {
            guard let partID = item.partID, let part = catalog.part(for: partID) else { continue }
            let id = "recent.\(partID.rawValue).\(item.workType.rawValue)"
            if result.contains(where: { $0.id == id }) { continue }
            result.append(MaintenanceEntryShortcut(
                id: id,
                localizationKey: part.localizationKey,
                items: [.init(partID: partID, workType: item.workType)]
            ))
            if result.count == limit { break }
        }
        return result
    }

    /// 定番1件を定期交換の明細列として組み立てます。
    ///
    /// 責務: 定番表の1行を入口へ変換します。
    private static func make(_ id: String, _ partIDs: [String]) -> MaintenanceEntryShortcut {
        MaintenanceEntryShortcut(
            id: id,
            localizationKey: "maintenance.shortcut.\(id)",
            items: partIDs.map { .init(partID: MaintenanceCatalogPartID(rawValue: $0), workType: .periodicReplacement) }
        )
    }
}
