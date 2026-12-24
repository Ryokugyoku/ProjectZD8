import Foundation
import GRDB
import ZD8Domain

/// GRDB/SQLiteへPID変換定義を保存します。
final class GRDBOBDPIDDefinitionRepository: OBDPIDDefinitionRepository {
    /// SQLiteの直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// 指定DB Queueへ製品版初期および拡張Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続を現行スキーマ利用可能状態へ移行してPID定義Repositoryを生成します。
    /// - Parameter databaseQueue: PID定義を保存するDB Queue。
    /// - Throws: Migrationを完了できない場合のGRDBエラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 登録済みの全PID定義（廃止済み含む）を識別子順で取得します。
    ///
    /// 責務: PIDテーブルの全レコードをService/PID/ヘッダー/キーの昇順でDomain定義へ復元します。
    /// - Returns: 登録済みPID定義の一覧。
    /// - Throws: SQLite読込または不正な列値の場合のエラー。
    func definitions() throws -> [OBDPIDDefinition] {
        try databaseQueue.read { database in
            let records = try OBDPIDDefinitionRecord
                .order(
                    Column("service"),
                    Column("pid"),
                    Column("headerKey"),
                    Column("definitionKey")
                )
                .fetchAll(database)
            return try decodeRecords(records)
        }
    }

    /// 廃止されていない有効なPID定義一覧を取得します。
    ///
    /// 責務: `isDeprecated == 0` のPID定義を識別子昇順でDomain定義へ復元します。
    /// - Returns: 有効なPID定義の一覧。
    /// - Throws: SQLite読込または不正な列値の場合のエラー。
    func activeDefinitions() throws -> [OBDPIDDefinition] {
        try databaseQueue.read { database in
            let records = try OBDPIDDefinitionRecord
                .filter(Column("isDeprecated") == false)
                .order(
                    Column("service"),
                    Column("pid"),
                    Column("headerKey"),
                    Column("definitionKey")
                )
                .fetchAll(database)
            return try decodeRecords(records)
        }
    }

    /// 指定車両型式に一致する有効な車種専用PID定義一覧を取得します。
    ///
    /// 責務: 正規化型式コードが一致し `isDeprecated == 0` の車種専用PID定義を返します。
    /// - Parameter modelCode: 正規化対象または正規化済みの車両型式コード。
    /// - Returns: 型式一致かつ有効な車種専用PID定義一覧。
    /// - Throws: SQLite読込または不正な列値の場合のエラー。
    func activeDefinitions(forVehicleModelCode modelCode: String) throws -> [OBDPIDDefinition] {
        guard let normalized = VehicleConnectionMatchingPolicy().normalizedModelCode(modelCode) else {
            return []
        }
        return try databaseQueue.read { database in
            let records = try OBDPIDDefinitionRecord
                .filter(Column("modelCodeKey") == normalized)
                .filter(Column("isDeprecated") == false)
                .order(
                    Column("service"),
                    Column("pid"),
                    Column("headerKey"),
                    Column("definitionKey")
                )
                .fetchAll(database)
            return try decodeRecords(records)
        }
    }

    /// 定義の改訂番号が新しい場合だけ `definitionKey` 単位で登録または更新します。
    ///
    /// 責務: 1件のPID定義を既存改訂を後退させずSQLiteへ保存します。
    /// - Parameter definition: 保存するPID定義。
    /// - Throws: SQLite書込みまたは制約確認に失敗した場合のGRDBエラー。
    func upsert(_ definition: OBDPIDDefinition) throws {
        try upsertAll([definition])
    }

    /// 複数のPID定義を原子的に一括登録または更新します。
    ///
    /// 責務: 単一トランザクション内で `definitionKey` ごとの改訂番号後退を防ぎながら一括保存します。
    /// - Parameter definitions: 保存するPID定義配列。
    /// - Throws: SQLite書込みまたは制約確認に失敗した場合のGRDBエラー。
    func upsertAll(_ definitions: [OBDPIDDefinition]) throws {
        guard !definitions.isEmpty else { return }
        try databaseQueue.write { database in
            for definition in definitions {
                try upsertRecord(definition, in: database)
            }
        }
    }

    /// 指定Service/PID/送信ヘッダーの現在定義を取得します。
    ///
    /// 責務: 複合識別子に一致するPID定義（有効優先・最新改訂順）をSQLiteから復元します。
    /// - Parameters:
    ///   - service: OBD Service番号。
    ///   - pid: Service内PID番号（`0...65535`）。
    ///   - header: 送信先11bit CANヘッダー。標準PIDでは `nil`。
    /// - Returns: 登録済みDomain定義。未登録の場合は `nil`。
    /// - Throws: SQLite読込または不正な列値の場合のエラー。
    func definition(service: UInt8, pid: UInt16, header: UInt16?) throws -> OBDPIDDefinition? {
        let headerKey = header.map(Int.init) ?? -1
        return try databaseQueue.read { database in
            let record = try OBDPIDDefinitionRecord
                .filter(Column("service") == Int(service))
                .filter(Column("pid") == Int(pid))
                .filter(Column("headerKey") == headerKey)
                .order(
                    Column("isDeprecated").asc,
                    Column("revision").desc,
                    Column("definitionKey").asc
                )
                .fetchOne(database)
            guard let record else { return nil }
            guard let definition = record.makeDomainDefinition() else {
                throw DatabaseError(message: "PID definition contains an out-of-range identifier")
            }
            return definition
        }
    }

    /// 1件のPID定義を改訂比較付きで `definitionKey` 主キーへ保存します。
    ///
    /// 責務: 既存改訂番号以上への更新のみを許可し、過去改訂による上書きを防止します。
    /// - Parameters:
    ///   - definition: 保存するDomain PID定義。
    ///   - database: 書込み中のSQLite接続。
    /// - Throws: SQLite書込み失敗時のGRDBエラー。
    private func upsertRecord(_ definition: OBDPIDDefinition, in database: Database) throws {
        let record = OBDPIDDefinitionRecord(definition: definition)
        let currentRevision = try Int.fetchOne(
            database,
            sql: "SELECT revision FROM obd_pid_definitions WHERE definitionKey = ?",
            arguments: [record.definitionKey]
        )
        guard currentRevision == nil || definition.revision > currentRevision! else { return }
        try record.save(database)
    }

    /// 読み込んだレコード配列をDomain定義配列へ変換します。
    ///
    /// 責務: 1件でも不正識別子・列挙値を含む場合に全体をエラーとして報告します。
    /// - Parameter records: 変換対象のレコード配列。
    /// - Returns: 復元済みDomain定義配列。
    /// - Throws: 範囲外識別子または不正列挙値を含む場合の `DatabaseError`。
    private func decodeRecords(_ records: [OBDPIDDefinitionRecord]) throws -> [OBDPIDDefinition] {
        try records.map { record in
            guard let definition = record.makeDomainDefinition() else {
                throw DatabaseError(message: "PID definition contains an out-of-range identifier")
            }
            return definition
        }
    }
}
