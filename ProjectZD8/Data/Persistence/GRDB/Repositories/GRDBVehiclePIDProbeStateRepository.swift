import Foundation
import GRDB
import ZD8Domain

/// 車両別の拡張PID初回プローブ状態および確定結果をGRDBへ保存します。
final class GRDBVehiclePIDProbeStateRepository: VehiclePIDProbeStateRepository, @unchecked Sendable {
    /// SQLiteの直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// 指定DB Queueへ製品版および拡張Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続を現行スキーマ利用可能状態へ移行してプローブ状態Repositoryを生成します。
    /// - Parameter databaseQueue: プローブ状態を保存するDB Queue。
    /// - Throws: Migrationに失敗した場合のGRDBエラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定車両の最新プローブ状態を取得します。
    ///
    /// 責務: 再プローブ要否判定に使用する車両単位のプローブ履歴を復元します。
    /// - Parameter vehicleID: 照会対象の車両識別子。
    /// - Returns: 保存済みプローブ状態。未プローブ時は `nil`。
    /// - Throws: SQLite読込または保存値不正の場合のエラー。
    func probeState(for vehicleID: VehicleID) throws -> VehiclePIDProbeState? {
        let key = vehicleID.rawValue.uuidString.lowercased()
        return try databaseQueue.read { database in
            guard let record = try VehiclePIDProbeStateRecord.fetchOne(database, key: key) else {
                return nil
            }
            guard let state = record.makeDomainState() else {
                throw DatabaseError(message: "Vehicle PID probe state contains an invalid identifier or revision")
            }
            return state
        }
    }

    /// 指定車両のPID候補ごとの確定プローブ結果一覧を取得します。
    ///
    /// 責務: 既知の対応・NRC非対応・NO DATA確定結果をService/PID/ヘッダー順で復元します。
    /// - Parameter vehicleID: 照会対象の車両識別子。
    /// - Returns: 確定済みプローブ結果の一覧。
    /// - Throws: SQLite読込または保存値不正の場合のエラー。
    func probeOutcomes(for vehicleID: VehicleID) throws -> [VehiclePIDProbeOutcome] {
        let key = vehicleID.rawValue.uuidString.lowercased()
        return try databaseQueue.read { database in
            let records = try VehiclePIDProbeOutcomeRecord
                .filter(Column("vehicleID") == key)
                .order(Column("service"), Column("pid"), Column("headerKey"))
                .fetchAll(database)
            return try records.map { record in
                guard let outcome = record.makeDomainOutcome() else {
                    throw DatabaseError(message: "Vehicle PID probe outcome contains an invalid value")
                }
                return outcome
            }
        }
    }

    /// 車両のプローブ状態と確定結果群を単一トランザクションで保存・更新します。
    ///
    /// 責務: 親プローブ状態と個別確定結果を整合検証した上で原子的に永続化します。
    /// - Parameters:
    ///   - state: 保存する車両プローブ状態。
    ///   - outcomes: 追加または更新する確定プローブ結果一覧。
    /// - Throws: 車両不一致またはSQLite書込失敗の場合のエラー。
    func saveProbeResult(state: VehiclePIDProbeState, outcomes: [VehiclePIDProbeOutcome]) throws {
        for outcome in outcomes where outcome.vehicleID != state.vehicleID {
            throw DatabaseError(message: "Vehicle PID probe outcome vehicleID must match state vehicleID")
        }
        try databaseQueue.write { database in
            try VehiclePIDProbeStateRecord(state: state).save(database)
            for outcome in outcomes {
                try VehiclePIDProbeOutcomeRecord(outcome: outcome).save(database)
            }
        }
    }

    /// 指定車両に紐づくプローブ状態と確定結果をすべて削除します。
    ///
    /// 責務: 車両削除または手動再プローブ時に残留プローブ状態と確定結果を原子的に一括消去します。
    /// - Parameter vehicleID: 削除対象の車両識別子。
    /// - Throws: SQLite削除に失敗した場合のGRDBエラー。
    func deleteProbeState(for vehicleID: VehicleID) throws {
        let key = vehicleID.rawValue.uuidString.lowercased()
        _ = try databaseQueue.write { database in
            try VehiclePIDProbeOutcomeRecord
                .filter(Column("vehicleID") == key)
                .deleteAll(database)
            try VehiclePIDProbeStateRecord
                .filter(Column("vehicleID") == key)
                .deleteAll(database)
        }
    }
}
