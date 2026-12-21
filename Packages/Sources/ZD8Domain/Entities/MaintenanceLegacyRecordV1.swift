import Foundation

/// 版番号のない旧形式の整備記録です。復号専用で、新形式へは変換して使います。
nonisolated public struct MaintenanceLegacyRecordV1: Identifiable, Equatable, Decodable, Sendable {
    /// 整備記録の安定IDです。
    public let id: MaintenanceRecordID
    /// 記録対象の登録車両IDです。
    public let vehicleID: VehicleID
    /// 旧形式で保存していた軽整備または重整備の区分です。
    public let kind: MaintenanceKind
    /// 一覧で作業を識別する表題です。
    public var title: String
    /// 整備を実施した日時です。
    public var performedAt: Date
    /// 整備時点の走行距離です。
    public var odometerKilometers: Double?
    /// 作業全体の記録です。
    public var notes: String
    /// 対象部品と実施作業です。
    public var workItems: [MaintenanceLegacyWorkItemV1]
    /// 写真です。
    public var photos: [MaintenancePhoto]
    /// 分解・締結追跡です。
    public var fastenerGroups: [MaintenanceFastenerGroup]
    /// 記録を作成した日時です。
    public let createdAt: Date
    /// 最後に更新した日時です。
    public var updatedAt: Date
    /// 削除墓石の日時です。
    public var deletedAt: Date?

    /// 各項目を指定して `MaintenanceLegacyRecordV1` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        id: MaintenanceRecordID,
        vehicleID: VehicleID,
        kind: MaintenanceKind,
        title: String,
        performedAt: Date,
        odometerKilometers: Double?,
        notes: String,
        workItems: [MaintenanceLegacyWorkItemV1],
        photos: [MaintenancePhoto],
        fastenerGroups: [MaintenanceFastenerGroup],
        createdAt: Date,
        updatedAt: Date,
        deletedAt: Date?
    ) {
        self.id = id
        self.vehicleID = vehicleID
        self.kind = kind
        self.title = title
        self.performedAt = performedAt
        self.odometerKilometers = odometerKilometers
        self.notes = notes
        self.workItems = workItems
        self.photos = photos
        self.fastenerGroups = fastenerGroups
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
    }
}
