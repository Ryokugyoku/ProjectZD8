import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 損傷の記録のテストで共有する、記録の組み立て補助です。
extension MaintenanceTestFixtures {
    /// 損傷の記録を組み立てます。
    ///
    /// 責務: 車両・発見日時・場所・種類・状態・削除の有無を指定して損傷の記録を作ります。
    /// `items` に明細を渡すと、明細を持つ損傷の記録(各計算から除かれるべきもの)を作れます。
    static func damageRecord(
        vehicle: VehicleID? = nil,
        at discoveredAt: Date,
        locations: [MaintenanceDamageLocation] = [.hood],
        kind: MaintenanceDamageKind? = .scratch,
        status: MaintenanceDamageStatus = .unrepaired,
        deleted: Bool = false,
        odometer: Double? = nil,
        items: [MaintenanceWorkItem] = []
    ) -> MaintenanceRecord {
        var record = Self.record(vehicle: vehicle, at: discoveredAt, odometer: odometer, deleted: deleted, items: items)
        var report = MaintenanceDamageReport()
        report.locations = locations
        report.kind = kind
        report.status = status
        record.damage = report
        return record
    }
}
