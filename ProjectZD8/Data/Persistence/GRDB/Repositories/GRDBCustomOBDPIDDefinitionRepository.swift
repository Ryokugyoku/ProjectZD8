import Foundation
import GRDB
import ZD8Domain

/// 端末内で作成した独自OBD PID定義と削除墓石をGRDB/SQLiteへ保存します。
final class GRDBCustomOBDPIDDefinitionRepository: CustomOBDPIDDefinitionRepository, @unchecked Sendable {
    /// SQLiteの直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// 指定DB Queueへ製品版および拡張Migrationを適用して生成します。
    ///
    /// 責務: 1件のSQLite接続を独自PIDテーブル利用可能状態へ移行してRepositoryを生成します。
    /// - Parameter databaseQueue: 独自PID定義を保存するDB Queue。
    /// - Throws: Migrationを完了できない場合のGRDBエラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定アカウントの有効な独自PID定義一覧（削除墓石を除く）を取得します。
    ///
    /// 責務: アカウントに属する未削除の独自PIDを最終更新日時の新しい順で返します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 未削除の独自PID定義一覧。
    /// - Throws: SQLite読込または不正レコード復号時のエラー。
    func activeDefinitions(for accountIdentifier: String) throws -> [CustomOBDPIDDefinition] {
        guard !accountIdentifier.isEmpty else { return [] }
        return try databaseQueue.read { database in
            let records = try CustomOBDPIDDefinitionRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("deletedAt") == nil)
                .order(Column("updatedAt").desc, Column("id").asc)
                .fetchAll(database)
            return try decodeRecords(records)
        }
    }

    /// 指定アカウント・車両に対応する有効な独自PID定義一覧を取得します。
    ///
    /// 責務: 対象車両固有の独自PIDおよびオプションで全車両共通（`vehicleID == nil`）定義を返します。
    /// - Parameters:
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象車両の識別子。
    ///   - includeShared: 全車両共通（`vehicleID == nil`）定義を含める場合は `true`。
    /// - Returns: 条件に一致する未削除の独自PID定義一覧。
    /// - Throws: SQLite読込または不正レコード復号時のエラー。
    func activeDefinitions(
        for accountIdentifier: String,
        vehicleID: VehicleID,
        includeShared: Bool
    ) throws -> [CustomOBDPIDDefinition] {
        guard !accountIdentifier.isEmpty else { return [] }
        let vehicleIDString = vehicleID.rawValue.uuidString.lowercased()
        let vehicleCondition = includeShared
            ? (Column("vehicleID") == vehicleIDString || Column("vehicleID") == nil)
            : (Column("vehicleID") == vehicleIDString)
        return try databaseQueue.read { database in
            let records = try CustomOBDPIDDefinitionRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("deletedAt") == nil)
                .filter(vehicleCondition)
                .order(Column("updatedAt").desc, Column("id").asc)
                .fetchAll(database)
            return try decodeRecords(records)
        }
    }

    /// 指定IDの独自PID定義を取得します（削除墓石は除外）。
    ///
    /// 責務: アカウント所有境界を検証しつつ単一の独自PID定義を復元します。
    /// - Parameters:
    ///   - id: 取得対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Returns: 一致する独自PID定義。存在しないか削除済みの場合は `nil`。
    /// - Throws: SQLite読込または不正レコード復号時のエラー。
    func definition(id: UUID, for accountIdentifier: String) throws -> CustomOBDPIDDefinition? {
        guard !accountIdentifier.isEmpty else { return nil }
        let idString = id.uuidString.lowercased()
        return try databaseQueue.read { database in
            let record = try CustomOBDPIDDefinitionRecord
                .filter(Column("id") == idString)
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("deletedAt") == nil)
                .fetchOne(database)
            guard let record else { return nil }
            guard let domainDefinition = record.makeDomainDefinition() else {
                throw DatabaseError(message: "Custom OBD PID definition contains an invalid field")
            }
            return domainDefinition
        }
    }

    /// 独自PID定義を登録または更新します。
    ///
    /// 責務: ローカル独自PID不変条件およびアカウント所有境界を検証した上でSQLiteへ保存します。
    /// - Parameter definition: 保存する独自PID定義。
    /// - Throws: スキーマ制約、アカウント不一致、または永続書込に失敗した場合のエラー。
    func upsert(_ definition: CustomOBDPIDDefinition) throws {
        guard !definition.accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Custom OBD PID definition accountIdentifier must not be empty")
        }
        guard definition.definition.originKind == .localCustom,
              definition.definition.verificationStatus == .experimental else {
            throw DatabaseError(message: "Custom OBD PID definition must be localCustom and experimental")
        }
        let record = CustomOBDPIDDefinitionRecord(customDefinition: definition)
        try databaseQueue.write { database in
            let existingAccount = try String.fetchOne(
                database,
                sql: "SELECT accountIdentifier FROM custom_obd_pid_definitions WHERE id = ?",
                arguments: [record.id]
            )
            if let existingAccount, existingAccount != definition.accountIdentifier {
                throw DatabaseError(message: "Custom OBD PID definition belongs to another account")
            }
            try record.save(database)
        }
    }

    /// 独自PID定義へ削除墓石を記録し、同一 `customPIDID` の未送信アウトボックスを整合キャンセルします。
    ///
    /// 責務: 単一トランザクション内で論理削除日時を設定し、未送信のコミュニティ投稿予約を除去します（MF-7）。
    /// - Parameters:
    ///   - id: 削除対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - deletedAt: 記録する削除日時。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func markDeleted(id: UUID, for accountIdentifier: String, deletedAt: Date) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        let idString = id.uuidString.lowercased()
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    UPDATE custom_obd_pid_definitions
                    SET deletedAt = ?,
                        updatedAt = CASE WHEN updatedAt < ? THEN ? ELSE updatedAt END
                    WHERE id = ? AND accountIdentifier = ? AND deletedAt IS NULL
                    """,
                arguments: [deletedAt, deletedAt, deletedAt, idString, accountIdentifier]
            )
            try database.execute(
                sql: """
                    DELETE FROM community_pid_submission_outbox
                    WHERE accountIdentifier = ?
                      AND customPIDID = ?
                      AND status IN ('queued', 'failed', 'uploading')
                    """,
                arguments: [accountIdentifier, idString]
            )
        }
    }

    /// 独自PID定義のコミュニティ投稿状態と公開レコード名を更新します。
    ///
    /// 責務: アウトボックス投入・送信完了・審査結果同期に伴う状態遷移を反映します。
    /// - Parameters:
    ///   - id: 更新対象の独自PID UUID。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - status: 新しいコミュニティ投稿状態。
    ///   - recordName: CloudKit Public DB レコード名（`csub-<UUID>`）。未設定時は `nil`。
    ///   - updatedAt: 更新日時。
    /// - Throws: 対象不在または永続書込に失敗した場合のエラー。
    func updateCommunityStatus(
        id: UUID,
        for accountIdentifier: String,
        status: CommunitySubmissionStatus,
        recordName: String?,
        updatedAt: Date
    ) throws {
        guard !accountIdentifier.isEmpty else {
            throw DatabaseError(message: "Account identifier must not be empty")
        }
        let idString = id.uuidString.lowercased()
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    UPDATE custom_obd_pid_definitions
                    SET communitySubmissionStatus = ?,
                        communityRecordName = ?,
                        updatedAt = CASE WHEN updatedAt < ? THEN ? ELSE updatedAt END
                    WHERE id = ? AND accountIdentifier = ? AND deletedAt IS NULL
                    """,
                arguments: [
                    status.rawValue,
                    recordName,
                    updatedAt,
                    updatedAt,
                    idString,
                    accountIdentifier
                ]
            )
            guard database.changesCount == 1 else {
                throw DatabaseError(message: "Custom OBD PID definition was not found")
            }
        }
    }

    /// 指定車両に紐づく独自PID定義のみをすべて削除します（`vehicleID == nil` の共通定義は保持）。
    ///
    /// 責務: 単一トランザクション内で対象車両専用独自PIDの未送信アウトボックスと定義行を消去し、共通定義を残置します。
    /// - Parameters:
    ///   - vehicleID: 削除対象の車両識別子。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(forVehicleID vehicleID: VehicleID, accountIdentifier: String) throws {
        guard !accountIdentifier.isEmpty else { return }
        let vehicleIDString = vehicleID.rawValue.uuidString.lowercased()
        try databaseQueue.write { database in
            try database.execute(
                sql: """
                    DELETE FROM community_pid_submission_outbox
                    WHERE accountIdentifier = ?
                      AND status IN ('queued', 'failed', 'uploading')
                      AND customPIDID IN (
                          SELECT id FROM custom_obd_pid_definitions
                          WHERE accountIdentifier = ? AND vehicleID = ?
                      )
                    """,
                arguments: [accountIdentifier, accountIdentifier, vehicleIDString]
            )
            try database.execute(
                sql: """
                    DELETE FROM custom_obd_pid_definitions
                    WHERE accountIdentifier = ? AND vehicleID = ?
                    """,
                arguments: [accountIdentifier, vehicleIDString]
            )
        }
    }

    /// 指定アカウントに属する独自PID定義（`vehicleID == nil` 含むすべて）を完全消去します。
    ///
    /// 責務: アカウント削除・遠隔失効時に端末内の全独自PIDデータを物理消去します。
    /// - Parameter accountIdentifier: 所有するAppleアカウント識別子。
    /// - Throws: 永続削除に失敗した場合のエラー。
    func deleteAll(for accountIdentifier: String) throws {
        guard !accountIdentifier.isEmpty else { return }
        _ = try databaseQueue.write { database in
            try CustomOBDPIDDefinitionRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .deleteAll(database)
        }
    }

    /// 読み込んだレコード配列をDomain独自PID定義配列へ変換します。
    ///
    /// 責務: 1件でも不正識別子・列挙値を含む場合に全体をエラーとして報告します。
    /// - Parameter records: 変換対象のレコード配列。
    /// - Returns: 復元済みDomain独自PID定義配列。
    /// - Throws: 不正フィールドを含む場合の `DatabaseError`。
    private func decodeRecords(_ records: [CustomOBDPIDDefinitionRecord]) throws -> [CustomOBDPIDDefinition] {
        try records.map { record in
            guard let definition = record.makeDomainDefinition() else {
                throw DatabaseError(message: "Custom OBD PID definition contains an invalid field")
            }
            return definition
        }
    }
}
