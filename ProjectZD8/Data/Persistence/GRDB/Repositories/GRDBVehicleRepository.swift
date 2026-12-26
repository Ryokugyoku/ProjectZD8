import Foundation
import GRDB
import ZD8Domain

/// GRDB/SQLite へ車両プロフィールと削除墓石をアカウント単位で永続化します。
final class GRDBVehicleRepository: VehicleRepository, @unchecked Sendable {
    /// SQLite の直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue
    /// 削除墓石へ記録する現在日時生成処理です。
    private let now: @Sendable () -> Date

    /// 指定 DB Queue へ Migration を適用して生成します。
    ///
    /// 責務: 1件の SQLite 接続を車両テーブル利用可能状態へ移行します。
    /// - Parameters:
    ///   - databaseQueue: 車両プロフィールを保存する DB Queue。
    ///   - now: 削除墓石の日時生成処理。既定は `Date.init`。
    /// - Throws: Migration を完了できない場合の GRDB エラー。
    init(databaseQueue: DatabaseQueue, now: @escaping @Sendable () -> Date = Date.init) throws {
        self.databaseQueue = databaseQueue
        self.now = now
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定アカウントの有効な登録車両（削除墓石を除く）を更新日時の新しい順で取得します。
    ///
    /// 責務: 1件のアカウントに属する未削除 SQLite 行を Domain 車両プロフィールへ復元します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Returns: 削除墓石を除き更新日時の新しい順に並ぶ車両一覧。
    /// - Throws: SQLite 読込または復号に失敗した場合のエラー。
    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        try await databaseQueue.read { database in
            try VehicleRecord
                .filter(Column("accountIdentifier") == accountIdentifier && Column("deletedAt") == nil)
                .order(Column("updatedAt").desc)
                .fetchAll(database)
                .map { try $0.makeDomainVehicle() }
        }
    }

    /// 指定アカウントに属する削除墓石を含む全車両プロフィールを取得します。
    ///
    /// 責務: 端末間同期およびアカウント消去のために削除墓石を含む全行を返します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Returns: 削除墓石を含む全車両プロフィール。
    /// - Throws: SQLite 読込または復号に失敗した場合のエラー。
    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        try await databaseQueue.read { database in
            try VehicleRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .order(Column("updatedAt").desc)
                .fetchAll(database)
                .map { try $0.makeDomainVehicle() }
        }
    }

    /// 指定アカウントへ車両プロフィールを作成または更新します。
    ///
    /// 責務: 1件の Domain 車両プロフィールを SQLite へ upsert します。
    /// - Parameters:
    ///   - vehicle: 保存する車両プロフィール。
    ///   - accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Throws: 符号化または SQLite 書込に失敗した場合のエラー。
    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {
        let stored = try VehicleRecord(vehicle: vehicle, accountIdentifier: accountIdentifier)
        try await databaseQueue.write { database in
            try stored.save(database)
        }
    }

    /// 指定アカウントの車両レコード集合を同期済み集合で置き換えます。
    ///
    /// 責務: 1件のアカウントに属する全車両行を1トランザクションで更新します。
    /// - Parameters:
    ///   - vehicles: 墓石を含む同期済み車両集合。
    ///   - accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Throws: 符号化または SQLite トランザクションに失敗した場合のエラー。
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {
        let stored = try vehicles.map { try VehicleRecord(vehicle: $0, accountIdentifier: accountIdentifier) }
        try await databaseQueue.write { database in
            try VehicleRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .deleteAll(database)
            for record in stored {
                try record.insert(database)
            }
        }
    }

    /// 指定アカウントの車両へ削除墓石を設定します。
    ///
    /// 責務: 対象行に削除日時と更新日時を設定して写真・解析設定・型式コード・検査期限・実験的PID収集フラグを消去します。未存在時は
    /// `VehicleRepositoryError.notFound` を送出し、既に削除済みの行は冪等に成功します。
    /// - Parameters:
    ///   - id: 削除する車両ID。
    ///   - accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Throws: 対象不在時の `VehicleRepositoryError.notFound`、または読書き・変換失敗時のエラー。
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {
        let idString = id.rawValue.uuidString.lowercased()
        let deletedAt = now()
        try await databaseQueue.write { database in
            guard let existing = try VehicleRecord
                .filter(Column("accountIdentifier") == accountIdentifier && Column("id") == idString)
                .fetchOne(database) else {
                throw VehicleRepositoryError.notFound
            }
            var vehicle = try existing.makeDomainVehicle()
            if existing.deletedAt != nil || vehicle.deletedAt != nil {
                return
            }
            vehicle.deletedAt = deletedAt
            vehicle.updatedAt = max(vehicle.updatedAt, deletedAt)
            vehicle.photoData = nil
            vehicle.analysisPreferences = nil
            vehicle.modelCode = nil
            vehicle.inspectionDueDate = nil
            vehicle.collectsExperimentalPIDs = false
            let updated = try VehicleRecord(vehicle: vehicle, accountIdentifier: accountIdentifier)
            try updated.save(database)
        }
    }

    /// 指定アカウントに属する車両レコード（墓石含む）をすべて物理削除します。
    ///
    /// 責務: アカウント削除や遠隔失効時に該当アカウントの全車両行を SQLite から除去します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Throws: SQLite 削除に失敗した場合のエラー。
    func deleteAllVehicles(for accountIdentifier: String) async throws {
        _ = try await databaseQueue.write { database in
            try VehicleRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .deleteAll(database)
        }
    }
}
