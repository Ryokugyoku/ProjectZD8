import Foundation

/// 外装の傷・損傷の内容です。発見日時は記録の `performedAt`、写真とメモは記録の `photos`・`notes` を使います。
nonisolated struct MaintenanceDamageReport: Equatable, Codable, Sendable {
    /// 傷のある場所です。選んだ順に並びます。
    var locations: [MaintenanceDamageLocation]
    /// 傷の種類です。
    var kind: MaintenanceDamageKind?
    /// 大きさの区分です。
    var size: MaintenanceDamageSize?
    /// 大きさの実寸(cm)です。
    var sizeCentimeters: Double?
    /// 発見した場所の自由入力です。
    var discoveredPlace: String
    /// 原因です。
    var cause: MaintenanceDamageCause?
    /// 修理状態です。
    var status: MaintenanceDamageStatus
    /// 修理を記録した整備記録のIDです。
    var repairRecordID: MaintenanceRecordID?

    /// 損傷の内容を生成します。
    ///
    /// 責務: 既定で場所なし・未修理の損傷を作ります。
    init(
        locations: [MaintenanceDamageLocation] = [],
        kind: MaintenanceDamageKind? = nil,
        size: MaintenanceDamageSize? = nil,
        sizeCentimeters: Double? = nil,
        discoveredPlace: String = "",
        cause: MaintenanceDamageCause? = nil,
        status: MaintenanceDamageStatus = .unrepaired,
        repairRecordID: MaintenanceRecordID? = nil
    ) {
        self.locations = locations
        self.kind = kind
        self.size = size
        self.sizeCentimeters = sizeCentimeters
        self.discoveredPlace = discoveredPlace
        self.cause = cause
        self.status = status
        self.repairRecordID = repairRecordID
    }
}
