import Foundation
import GRDB
import ZD8Domain

/// 車両別対応PIDと収集選択をGRDBへ保存します。
final class GRDBVehiclePIDCapabilityRepository: VehiclePIDCapabilityRepository, AccountVehiclePIDCapabilityErasureRepository, @unchecked Sendable {
    /// SQLiteの直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// 指定DB Queueへ製品版初期および拡張Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続を現行スキーマ利用可能状態へ移行して車両別PID Repositoryを生成します。
    /// - Parameter databaseQueue: 車両別PID設定を保存するDB Queue。
    /// - Throws: Migrationに失敗した場合のGRDBエラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定車両で確認済みの対応PIDを取得します。
    ///
    /// 責務: 1件の車両IDに属する対応PIDをService/PID/ヘッダー順で復元します。
    /// - Parameter vehicleID: 照会する車両ID。
    /// - Returns: 永続化済み対応PID設定。
    /// - Throws: SQLite読込または不正レコードの場合のエラー。
    func capabilities(for vehicleID: VehicleID) throws -> [VehiclePIDCapability] {
        try databaseQueue.read { database in
            let records = try VehiclePIDCapabilityRecord
                .filter(Column("vehicleID") == vehicleID.rawValue.uuidString.lowercased())
                .order(Column("service"), Column("pid"), Column("headerKey"))
                .fetchAll(database)
            return try records.map {
                guard let capability = $0.makeDomainCapability() else {
                    throw DatabaseError(message: "Vehicle PID capability contains an invalid identifier")
                }
                return capability
            }
        }
    }

    /// 未収集車両へ対応PIDを全件収集有効で登録します。
    ///
    /// 責務: 0件の車両スコープへ探索結果を原子的に初期登録します。
    /// - Parameters:
    ///   - capabilities: 登録する対応PID。
    ///   - vehicleID: 登録先の車両ID。
    /// - Throws: 既存レコードまたはSQLite書込失敗の場合のエラー。
    func insertInitial(_ capabilities: [VehiclePIDCapability], for vehicleID: VehicleID) throws {
        try databaseQueue.write { database in
            let count = try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM vehicle_pid_capabilities WHERE vehicleID = ?",
                arguments: [vehicleID.rawValue.uuidString.lowercased()]
            ) ?? 0
            guard count == 0 else { throw DatabaseError(message: "Vehicle PID capabilities already exist") }
            for capability in capabilities {
                guard capability.id.vehicleID == vehicleID, capability.isCollectionEnabled else {
                    throw DatabaseError(message: "Initial vehicle PID capabilities must match the vehicle and be enabled")
                }
                try VehiclePIDCapabilityRecord(capability: capability).insert(database)
            }
        }
    }

    /// 応答確認済みPIDを既存選択へ追加します。
    ///
    /// 責務: 1台の車両へ未登録の対応PIDだけを収集有効で追加します。
    /// - Parameters:
    ///   - capabilities: 新たに応答したPID設定。
    ///   - vehicleID: 登録先の車両ID。
    /// - Throws: 車両不一致またはSQLite書込失敗の場合のエラー。
    func mergeDiscovered(_ capabilities: [VehiclePIDCapability], for vehicleID: VehicleID) throws {
        try databaseQueue.write { database in
            for capability in capabilities {
                guard capability.id.vehicleID == vehicleID, capability.isCollectionEnabled else {
                    throw DatabaseError(message: "Discovered vehicle PID capabilities must match the vehicle and be enabled")
                }
                try VehiclePIDCapabilityRecord(capability: capability).insert(database, onConflict: .ignore)
            }
        }
    }

    /// 1件の対応PIDの収集選択を更新します。
    ///
    /// 責務: 指定車両の `(service, pid, headerKey)` に一致するPIDだけの収集有効状態を変更します。
    /// - Parameters:
    ///   - isEnabled: 新しい収集有効状態。
    ///   - request: 更新するService/PID/送信ヘッダー要求。
    ///   - vehicleID: 更新対象の車両ID。
    /// - Throws: 対象不在またはSQLite書込失敗の場合のエラー。
    func setCollectionEnabled(_ isEnabled: Bool, for request: OBDPIDRequest, vehicleID: VehicleID) throws {
        let headerKey = request.header.map(Int.init) ?? -1
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    UPDATE vehicle_pid_capabilities
                    SET isCollectionEnabled = ?
                    WHERE vehicleID = ? AND service = ? AND pid = ? AND headerKey = ?
                    """,
                arguments: [
                    isEnabled,
                    vehicleID.rawValue.uuidString.lowercased(),
                    Int(request.service),
                    Int(request.pid),
                    headerKey
                ]
            )
            guard database.changesCount == 1 else { throw DatabaseError(message: "Vehicle PID capability was not found") }
        }
    }

    /// 指定車両群のPID対応情報、プローブ状態、確定プローブ結果、および共通指標採用元を同一トランザクションで一括削除します。
    ///
    /// 責務: 車両削除およびアカウント削除時に車両別PID設定、プローブ履歴、共通指標手動採用元を原子的に一括消去します。
    /// - Parameter vehicleIDs: 削除対象の車両ID群。
    /// - Throws: SQLite削除を完了できない場合のGRDBエラー。
    func deleteCapabilities(for vehicleIDs: [VehicleID]) throws {
        guard !vehicleIDs.isEmpty else { return }
        let identifiers = vehicleIDs.map { $0.rawValue.uuidString.lowercased() }
        _ = try databaseQueue.write { database in
            try VehiclePIDMetricPreferenceRecord
                .filter(identifiers.contains(Column("vehicleID")))
                .deleteAll(database)
            try VehiclePIDProbeOutcomeRecord
                .filter(identifiers.contains(Column("vehicleID")))
                .deleteAll(database)
            try VehiclePIDProbeStateRecord
                .filter(identifiers.contains(Column("vehicleID")))
                .deleteAll(database)
            try VehiclePIDCapabilityRecord
                .filter(identifiers.contains(Column("vehicleID")))
                .deleteAll(database)
        }
    }
}
