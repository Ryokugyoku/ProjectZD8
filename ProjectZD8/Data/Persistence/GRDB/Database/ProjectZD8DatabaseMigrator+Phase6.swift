import GRDB

extension ProjectZD8DatabaseMigrator {
    /// 取得PID要求テーブルをRawログ削除連動(`ON DELETE CASCADE`)付きの外部キー定義へ再作成します。
    ///
    /// 責務: 既存行を保持したまま `connection_session_acquisition_pid_requests` の
    /// `(sessionID, rawSequence)` 外部キーへ `ON DELETE CASCADE` を付与し、関連トリガーと索引を同等再作成して整合検証します。
    /// - Parameter database: テーブルを再作成するSQLite接続。
    /// - Throws: SQL実行失敗、または `PRAGMA foreign_key_check` で違反が検出された場合の `DatabaseError`。
    nonisolated static func recreateAcquisitionPIDRequestsWithRawCascade(in database: Database) throws {
        try database.execute(
            sql: ConnectionSessionAcquisitionBatchEvidenceSchema.pidRequestsTableSQL(
                tableName: "connection_session_acquisition_pid_requests_new",
                cascadeRawDelete: true
            )
        )
        try database.execute(sql: """
            INSERT INTO connection_session_acquisition_pid_requests_new (
                sessionID,
                batchOrdinal,
                requestOrdinal,
                manifestPIDOrdinal,
                dispatchState,
                transportOutcome,
                valueOutcome,
                rawSequence,
                elapsedNanoseconds,
                reasonCode,
                isSealed
            )
            SELECT
                sessionID,
                batchOrdinal,
                requestOrdinal,
                manifestPIDOrdinal,
                dispatchState,
                transportOutcome,
                valueOutcome,
                rawSequence,
                elapsedNanoseconds,
                reasonCode,
                isSealed
            FROM connection_session_acquisition_pid_requests;

            DROP TRIGGER IF EXISTS acquisition_request_update_guard;
            DROP TRIGGER IF EXISTS acquisition_completed_batch_guard;
            DROP INDEX IF EXISTS acquisition_pid_requests_pid_outcome;
            DROP TABLE connection_session_acquisition_pid_requests;
            ALTER TABLE connection_session_acquisition_pid_requests_new
                RENAME TO connection_session_acquisition_pid_requests;
            """)
        try ConnectionSessionAcquisitionBatchEvidenceSchema.createPIDRequestsOutcomeIndex(in: database)
        try ConnectionSessionAcquisitionBatchEvidenceSchema.createPIDRequestUpdateGuard(in: database)
        try ConnectionSessionAcquisitionBatchEvidenceSchema.createCompletedBatchGuard(in: database)
        try verifyForeignKeys(on: "connection_session_acquisition_pid_requests", in: database)
        try verifyForeignKeys(on: "connection_session_acquisition_batches", in: database)
    }

    /// 接続セッション表へ後付け車両紐付けの同期列を追加します。
    ///
    /// 責務: 既存セッション行を変更せず、`vehicleUpdatedAt` と `metadataPendingPublish` 列を追加します。
    /// - Parameter database: 列を追加するSQLite接続。
    /// - Throws: 列追加に失敗した場合のGRDBエラー。
    nonisolated static func addConnectionSessionVehicleSyncColumns(in database: Database) throws {
        try database.execute(sql: """
            ALTER TABLE connection_sessions ADD COLUMN vehicleUpdatedAt DATETIME;
            ALTER TABLE connection_sessions ADD COLUMN metadataPendingPublish INTEGER NOT NULL DEFAULT 0
                CHECK (metadataPendingPublish IN (0, 1));
            """)
    }

    /// 指定テーブルに対するSQLite外部キー整合チェックを実行します。
    ///
    /// 責務: `PRAGMA foreign_key_check` が1行でも違反を返した場合にエラーを送出して移行をロールバックさせます。
    /// - Parameters:
    ///   - table: 検証するテーブル名。
    ///   - database: 検証を実行するSQLite接続。
    /// - Throws: 外部キー違反が存在する場合の `DatabaseError`。
    nonisolated private static func verifyForeignKeys(on table: String, in database: Database) throws {
        let violations = try Row.fetchAll(database, sql: "PRAGMA foreign_key_check(\(table))")
        if !violations.isEmpty {
            throw DatabaseError(
                resultCode: .SQLITE_CONSTRAINT_FOREIGNKEY,
                message: "Foreign key check failed on \(table)"
            )
        }
    }
}
