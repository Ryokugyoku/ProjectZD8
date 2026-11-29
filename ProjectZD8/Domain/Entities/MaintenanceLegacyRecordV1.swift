import Foundation

/// 版番号のない旧形式の整備記録です。復号専用で、新形式へは変換して使います。
nonisolated struct MaintenanceLegacyRecordV1: Identifiable, Equatable, Decodable, Sendable {
    /// 整備記録の安定IDです。
    let id: MaintenanceRecordID
    /// 記録対象の登録車両IDです。
    let vehicleID: VehicleID
    /// 旧形式で保存していた軽整備または重整備の区分です。
    let kind: MaintenanceKind
    /// 一覧で作業を識別する表題です。
    var title: String
    /// 整備を実施した日時です。
    var performedAt: Date
    /// 整備時点の走行距離です。
    var odometerKilometers: Double?
    /// 作業全体の記録です。
    var notes: String
    /// 対象部品と実施作業です。
    var workItems: [MaintenanceLegacyWorkItemV1]
    /// 写真です。
    var photos: [MaintenancePhoto]
    /// 分解・締結追跡です。
    var fastenerGroups: [MaintenanceFastenerGroup]
    /// 記録を作成した日時です。
    let createdAt: Date
    /// 最後に更新した日時です。
    var updatedAt: Date
    /// 削除墓石の日時です。
    var deletedAt: Date?
}
