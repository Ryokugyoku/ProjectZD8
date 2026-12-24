import Foundation
import GRDB
import ZD8Domain

/// CloudKit Public DB 共通PIDマスタの型式別同期状態をGRDBへ保存します。
final class GRDBPublicPIDMasterSyncStateRepository: PublicPIDMasterSyncStateRepository, @unchecked Sendable {
    /// SQLiteの直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// 指定DB Queueへ製品版および拡張Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続を現行スキーマ利用可能状態へ移行してPublic DB同期状態Repositoryを生成します。
    /// - Parameter databaseQueue: 同期状態を保存するDB Queue。
    /// - Throws: Migrationに失敗した場合のGRDBエラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定車両型式コードの同期状態を取得します。
    ///
    /// 責務: 正規化済み車両型式コードに対応する同期履歴・バックオフ期限をSQLiteから復元します。
    /// - Parameter vehicleModelCode: 正規化対象または正規化済みの車両型式コード。
    /// - Returns: 保存済み同期状態。未同期または不正型式コード時は `nil`。
    /// - Throws: SQLite読込または保存値不正の場合のエラー。
    func syncState(for vehicleModelCode: String) throws -> PublicPIDMasterSyncState? {
        guard let normalized = VehicleConnectionMatchingPolicy().normalizedModelCode(vehicleModelCode) else {
            return nil
        }
        return try databaseQueue.read { database in
            guard let record = try PublicPIDMasterSyncStateRecord.fetchOne(database, key: normalized) else {
                return nil
            }
            guard let state = record.makeDomainState() else {
                throw DatabaseError(message: "Public PID master sync state contains an invalid record")
            }
            return state
        }
    }

    /// 車両型式コードごとの同期状態を登録または更新します。
    ///
    /// 責務: 型式コードを正規化して検証した上で、連続正常改訂番号とTTL/バックオフ日時を永続化します。
    /// - Parameter state: 保存する同期状態。
    /// - Throws: 型式コード不正またはSQLite書込失敗の場合のエラー。
    func upsertSyncState(_ state: PublicPIDMasterSyncState) throws {
        guard let normalized = VehicleConnectionMatchingPolicy().normalizedModelCode(state.vehicleModelCode) else {
            throw DatabaseError(message: "Public PID master sync state requires a valid vehicleModelCode")
        }
        let normalizedState = PublicPIDMasterSyncState(
            vehicleModelCode: normalized,
            lastSyncedRevision: state.lastSyncedRevision,
            lastSyncedAt: state.lastSyncedAt,
            lastAttemptedAt: state.lastAttemptedAt,
            retryAfterUntil: state.retryAfterUntil,
            lastErrorCode: state.lastErrorCode
        )
        try databaseQueue.write { database in
            try PublicPIDMasterSyncStateRecord(state: normalizedState).save(database)
        }
    }
}
