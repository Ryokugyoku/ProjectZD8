import Foundation
import GRDB
import ZD8Domain

/// `vehicle_pid_probe_states` テーブルと車両単位プローブ状態を相互変換します。
nonisolated struct VehiclePIDProbeStateRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "vehicle_pid_probe_states"

    /// 車両ID文字列（小文字UUID）です。
    let vehicleID: String
    /// プローブ時に使用した正規化車両型式コードです。
    let vehicleModelCode: String?
    /// プローブ完了時点の最大マスタ改訂番号です。
    let probedMasterRevision: Int
    /// プローブ時に使用した車両モデル年です。
    let modelYear: Int?
    /// プローブ実施日時です。
    let probedAt: Date

    /// Domainプローブ状態をSQLite行へ変換します。
    ///
    /// 責務: 1台の車両の初回プローブ状態スナップショットをSQLite列型へ写像します。
    /// - Parameter state: 永続化する車両プローブ状態。
    init(state: VehiclePIDProbeState) {
        vehicleID = state.vehicleID.rawValue.uuidString.lowercased()
        vehicleModelCode = state.vehicleModelCode
        probedMasterRevision = state.probedMasterRevision
        modelYear = state.modelYear
        probedAt = state.probedAt
    }

    /// SQLite行をDomainプローブ状態へ復元します。
    ///
    /// 責務: 検証済みSQLite列を車両単位のプローブ状態へ写像します。
    /// - Returns: UUIDと改訂番号が有効な場合のDomainプローブ状態。不正時は `nil`。
    func makeDomainState() -> VehiclePIDProbeState? {
        guard let uuid = UUID(uuidString: vehicleID),
              probedMasterRevision >= 0 else {
            return nil
        }
        return VehiclePIDProbeState(
            vehicleID: VehicleID(rawValue: uuid),
            vehicleModelCode: vehicleModelCode,
            probedMasterRevision: probedMasterRevision,
            modelYear: modelYear,
            probedAt: probedAt
        )
    }
}
