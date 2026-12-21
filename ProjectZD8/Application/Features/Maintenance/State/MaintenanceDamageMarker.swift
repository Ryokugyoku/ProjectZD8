import Foundation
import ZD8Domain

/// 車の図に出す、未修理の傷の1か所の印です。
nonisolated struct MaintenanceDamageMarker: Identifiable, Equatable, Sendable {
    /// 元の記録のID。
    let recordID: MaintenanceRecordID
    /// 印の場所です。
    let location: MaintenanceDamageLocation
    /// 傷の種類です。
    let kind: MaintenanceDamageKind?
    /// 傷を発見した日時です。
    let discoveredAt: Date

    /// 記録IDと場所から作る識別子です。
    var id: String { "\(recordID.rawValue.uuidString)-\(location.rawValue)" }
}
