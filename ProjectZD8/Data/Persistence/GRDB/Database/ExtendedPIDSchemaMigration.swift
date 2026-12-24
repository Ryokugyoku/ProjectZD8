import Foundation
import GRDB
import ZD8Domain

/// 拡張PID（16bit DID・送受信ヘッダー）、プローブ状態、Public DB同期状態への非破壊スキーマ移行を定義します。
nonisolated enum ExtendedPIDSchemaMigration {
    /// 既存データを保持したまま拡張PIDおよび共通マスタ関連スキーマへ移行します。
    ///
    /// 責務: テーブル再構築・新設・列追加・全トリガ/索引再作成・外部キー整合検証を単一移行境界で実行します。
    /// - Parameter database: `foreignKeyChecks: .deferred` 下で開かれたSQLite接続。
    /// - Throws: DDL/DML失敗、または `PRAGMA foreign_key_check` 違反時の `DatabaseError`。
    static func migrate(in database: Database) throws {
        try migrateOBDPIDDefinitions(in: database)
        try migrateVehiclePIDCapabilities(in: database)
        try createProbeAndSyncTables(in: database)
        try addConnectionSessionExtendedPIDColumn(in: database)
        try migrateConnectionSessionRawLogs(in: database)
        try migrateAcquisitionTables(in: database)
        try verifyForeignKeyIntegrity(in: database)
    }

    /// `obd_pid_definitions` を16bit `pid`・`definitionKey` 主キー・拡張メタデータ列へ非破壊再構築します。
    ///
    /// 責務: 既存定義の8列正規化キーをDomain規則と文字単位一致で算出し、重複なく新テーブルへ移行します。
    /// - Parameter database: SQLite接続。
    /// - Throws: テーブル再作成・移行・索引作成に失敗した場合のGRDBエラー。
    private static func migrateOBDPIDDefinitions(in database: Database) throws {
        try createNewOBDPIDDefinitionsTable(in: database)
        let rows = try Row.fetchAll(database, sql: """
            SELECT service, pid, header, vehicleModelCode, nameKey, requiredByteCount,
                   formula, unit, minimumValue, maximumValue, sourceURI, revision,
                   summaryKey, highValueKey, lowValueKey, correlationKey
            FROM obd_pid_definitions
            """)
        for row in rows {
            try insertMigratedDefinitionRow(row, into: database)
        }
        try database.execute(sql: """
            DROP TABLE obd_pid_definitions;
            ALTER TABLE obd_pid_definitions_new RENAME TO obd_pid_definitions;
            CREATE UNIQUE INDEX obd_pid_definitions_natural_key_unique
                ON obd_pid_definitions(
                    service, pid, headerKey, modelCodeKey,
                    transmissionType, modelYearFromKey, modelYearToKey, vinPrefixKey
                );
            CREATE INDEX obd_pid_definitions_model_revision
                ON obd_pid_definitions(vehicleModelCode, isDeprecated, revision);
            """)
    }

    /// 再構築先の `obd_pid_definitions_new` テーブルを作成します。
    ///
    /// 責務: 16bit `pid`・11bitヘッダー・3分類・既存3 CHECK制約を持つ新定義表を作成します。
    /// - Parameter database: SQLite接続。
    /// - Throws: テーブル作成に失敗した場合のGRDBエラー。
    private static func createNewOBDPIDDefinitionsTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE obd_pid_definitions_new (
                definitionKey TEXT PRIMARY KEY NOT NULL CHECK (length(definitionKey) > 0),
                service INTEGER NOT NULL CHECK (service BETWEEN 0 AND 255),
                pid INTEGER NOT NULL CHECK (pid BETWEEN 0 AND 65535),
                header INTEGER CHECK (header IS NULL OR (header BETWEEN 0 AND 2047)),
                headerKey INTEGER NOT NULL DEFAULT -1,
                responseHeader INTEGER CHECK (responseHeader IS NULL OR (responseHeader BETWEEN 0 AND 2047)),
                vehicleModelCode TEXT,
                modelCodeKey TEXT NOT NULL DEFAULT '',
                canonicalMetricKey TEXT,
                transmissionType TEXT NOT NULL DEFAULT 'ANY'
                    CHECK (transmissionType IN ('ANY','AT','MT','CVT')),
                modelYearFrom INTEGER,
                modelYearFromKey INTEGER NOT NULL DEFAULT -1,
                modelYearTo INTEGER,
                modelYearToKey INTEGER NOT NULL DEFAULT -1,
                vinPrefix TEXT,
                vinPrefixKey TEXT NOT NULL DEFAULT '',
                nameKey TEXT NOT NULL CHECK (length(nameKey) > 0),
                requiredByteCount INTEGER CHECK (requiredByteCount BETWEEN 1 AND 8),
                formula TEXT,
                unit TEXT NOT NULL,
                minimumValue DOUBLE,
                maximumValue DOUBLE,
                priority INTEGER NOT NULL DEFAULT 1,
                pollingTier TEXT NOT NULL DEFAULT 'normal'
                    CHECK (pollingTier IN ('high','normal','low')),
                verificationStatus TEXT NOT NULL DEFAULT 'verified'
                    CHECK (verificationStatus IN ('verified','experimental')),
                isDeprecated INTEGER NOT NULL DEFAULT 0 CHECK (isDeprecated IN (0, 1)),
                masterSource TEXT NOT NULL DEFAULT 'bundled'
                    CHECK (masterSource IN ('bundled','cloudkitPublic')),
                sourceURI TEXT NOT NULL CHECK (length(sourceURI) > 0),
                revision INTEGER NOT NULL CHECK (revision >= 1),
                summaryKey TEXT NOT NULL,
                highValueKey TEXT NOT NULL,
                lowValueKey TEXT NOT NULL,
                correlationKey TEXT NOT NULL,
                CHECK ((header IS NULL AND vehicleModelCode IS NULL)
                    OR (header IS NOT NULL AND vehicleModelCode IS NOT NULL)),
                CHECK ((requiredByteCount IS NULL AND formula IS NULL)
                    OR (requiredByteCount IS NOT NULL AND formula IS NOT NULL AND length(formula) > 0)),
                CHECK ((minimumValue IS NULL AND maximumValue IS NULL)
                    OR (minimumValue IS NOT NULL AND maximumValue IS NOT NULL AND minimumValue <= maximumValue))
            );
            """)
    }

    /// 旧 `obd_pid_definitions` の1行から `definitionKey` を決定生成して新テーブルへ挿入します。
    ///
    /// 責務: `OBDPIDDefinition.definitionKey` と完全一致する8列正規化キーを付与して既存定義を移行します。
    /// - Parameters:
    ///   - row: 旧 `obd_pid_definitions` の1行。
    ///   - database: SQLite接続。
    /// - Throws: SQLite挿入に失敗した場合のGRDBエラー。
    private static func insertMigratedDefinitionRow(_ row: Row, into database: Database) throws {
        let service: Int = row["service"]
        let pid: Int = row["pid"]
        let header: Int? = row["header"]
        let headerKey = header ?? -1
        let vehicleModelCode: String? = row["vehicleModelCode"]
        let modelCodeKey = VehicleConnectionMatchingPolicy().normalizedModelCode(vehicleModelCode) ?? ""
        let definitionKey = "s\(service)-p\(pid)-h\(headerKey)-m\(modelCodeKey)-tANY-yf-1-yt-1-v"
        try database.execute(
            sql: """
                INSERT INTO obd_pid_definitions_new (
                    definitionKey, service, pid, header, headerKey, responseHeader,
                    vehicleModelCode, modelCodeKey, canonicalMetricKey, transmissionType,
                    modelYearFrom, modelYearFromKey, modelYearTo, modelYearToKey,
                    vinPrefix, vinPrefixKey, nameKey, requiredByteCount, formula, unit,
                    minimumValue, maximumValue, priority, pollingTier, verificationStatus,
                    isDeprecated, masterSource, sourceURI, revision,
                    summaryKey, highValueKey, lowValueKey, correlationKey
                ) VALUES (
                    ?, ?, ?, ?, ?, NULL,
                    ?, ?, NULL, 'ANY',
                    NULL, -1, NULL, -1,
                    NULL, '', ?, ?, ?, ?,
                    ?, ?, 1, 'normal', 'verified',
                    0, 'bundled', ?, ?,
                    ?, ?, ?, ?
                )
                """,
            arguments: [
                definitionKey, service, pid, header, headerKey,
                vehicleModelCode, modelCodeKey,
                row["nameKey"], row["requiredByteCount"], row["formula"], row["unit"],
                row["minimumValue"], row["maximumValue"], row["sourceURI"], row["revision"],
                row["summaryKey"], row["highValueKey"], row["lowValueKey"], row["correlationKey"]
            ]
        )
    }

    /// `vehicle_pid_capabilities` を16bit `pid`・`header`・`headerKey` 主キーへ非破壊再構築します。
    ///
    /// 責務: 既存の車両別設定を `header = NULL, headerKey = -1` として新複合主キー表へ移行します。
    /// - Parameter database: SQLite接続。
    /// - Throws: テーブル再作成・移行に失敗した場合のGRDBエラー。
    private static func migrateVehiclePIDCapabilities(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE vehicle_pid_capabilities_new (
                vehicleID TEXT NOT NULL COLLATE NOCASE,
                service INTEGER NOT NULL CHECK (service BETWEEN 0 AND 255),
                pid INTEGER NOT NULL CHECK (pid BETWEEN 0 AND 65535),
                header INTEGER CHECK (header IS NULL OR (header BETWEEN 0 AND 2047)),
                headerKey INTEGER NOT NULL DEFAULT -1,
                isCollectionEnabled BOOLEAN NOT NULL DEFAULT 1,
                discoveredAt DATETIME NOT NULL,
                PRIMARY KEY (vehicleID, service, pid, headerKey)
            );
            INSERT INTO vehicle_pid_capabilities_new (
                vehicleID, service, pid, header, headerKey, isCollectionEnabled, discoveredAt
            )
            SELECT vehicleID, service, pid, NULL, -1, isCollectionEnabled, discoveredAt
            FROM vehicle_pid_capabilities;
            DROP TABLE vehicle_pid_capabilities;
            ALTER TABLE vehicle_pid_capabilities_new RENAME TO vehicle_pid_capabilities;
            """)
    }

    /// 初回プローブ状態・確定結果およびPublic DB同期状態テーブルを新設します。
    ///
    /// 責務: `vehicle_pid_probe_states`, `vehicle_pid_probe_outcomes`, `public_pid_master_sync_states` を作成します。
    /// - Parameter database: SQLite接続。
    /// - Throws: テーブル作成に失敗した場合のGRDBエラー。
    private static func createProbeAndSyncTables(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE vehicle_pid_probe_states (
                vehicleID TEXT PRIMARY KEY NOT NULL COLLATE NOCASE,
                vehicleModelCode TEXT,
                probedMasterRevision INTEGER NOT NULL CHECK (probedMasterRevision >= 0),
                modelYear INTEGER,
                probedAt DATETIME NOT NULL
            );
            CREATE TABLE vehicle_pid_probe_outcomes (
                vehicleID TEXT NOT NULL COLLATE NOCASE
                    REFERENCES vehicle_pid_probe_states(vehicleID) ON DELETE CASCADE,
                service INTEGER NOT NULL CHECK (service BETWEEN 0 AND 255),
                pid INTEGER NOT NULL CHECK (pid BETWEEN 0 AND 65535),
                header INTEGER CHECK (header IS NULL OR (header BETWEEN 0 AND 2047)),
                headerKey INTEGER NOT NULL DEFAULT -1,
                outcomeKind TEXT NOT NULL
                    CHECK (outcomeKind IN ('supported','unsupportedNRC11','unsupportedNRC31','noData')),
                probedRevision INTEGER NOT NULL CHECK (probedRevision >= 0),
                probedAt DATETIME NOT NULL,
                PRIMARY KEY (vehicleID, service, pid, headerKey)
            );
            CREATE TABLE public_pid_master_sync_states (
                vehicleModelCode TEXT PRIMARY KEY NOT NULL CHECK (length(vehicleModelCode) > 0),
                lastSyncedRevision INTEGER NOT NULL DEFAULT 0 CHECK (lastSyncedRevision >= 0),
                lastSyncedAt DATETIME,
                lastAttemptedAt DATETIME,
                retryAfterUntil DATETIME,
                lastErrorCode TEXT
            );
            """)
    }

    /// `connection_sessions` テーブルへ拡張PID転送形式v3要否フラグ列を追加します。
    ///
    /// 責務: 既存セッション行を `requiresExtendedPIDFormat = 0` で保持したまま列追加します。
    /// - Parameter database: SQLite接続。
    /// - Throws: 列追加に失敗した場合のGRDBエラー。
    private static func addConnectionSessionExtendedPIDColumn(in database: Database) throws {
        try database.execute(sql: """
            ALTER TABLE connection_sessions
                ADD COLUMN requiresExtendedPIDFormat INTEGER NOT NULL DEFAULT 0
                CHECK (requiresExtendedPIDFormat IN (0, 1));
            """)
    }

    /// `connection_session_raw_logs` を16bit `pid`・`header` 列付きへ非破壊再構築します。
    ///
    /// 責務: 既存Rawログと親子カスケード削除・検索索引を保持したまま `pid` 範囲拡張と `header` 列を追加します。
    /// - Parameter database: SQLite接続。
    /// - Throws: テーブル再作成・移行・索引作成に失敗した場合のGRDBエラー。
    private static func migrateConnectionSessionRawLogs(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE connection_session_raw_logs_new (
                sessionID TEXT NOT NULL
                    REFERENCES connection_sessions(id) ON DELETE CASCADE,
                sequence INTEGER NOT NULL CHECK (sequence >= 0),
                observedAt DATETIME NOT NULL,
                batchElapsedNanoseconds INTEGER NOT NULL CHECK (batchElapsedNanoseconds >= 0),
                service INTEGER NOT NULL CHECK (service BETWEEN 0 AND 255),
                pid INTEGER NOT NULL CHECK (pid BETWEEN 0 AND 65535),
                header INTEGER CHECK (header IS NULL OR (header BETWEEN 0 AND 2047)),
                payload BLOB NOT NULL,
                segmentOrdinal INTEGER,
                monotonicNanoseconds INTEGER
                    CHECK (monotonicNanoseconds IS NULL OR monotonicNanoseconds >= 0),
                PRIMARY KEY (sessionID, sequence)
            );
            INSERT INTO connection_session_raw_logs_new (
                sessionID, sequence, observedAt, batchElapsedNanoseconds,
                service, pid, header, payload, segmentOrdinal, monotonicNanoseconds
            )
            SELECT
                sessionID, sequence, observedAt, batchElapsedNanoseconds,
                service, pid, NULL, payload, segmentOrdinal, monotonicNanoseconds
            FROM connection_session_raw_logs;
            DROP INDEX IF EXISTS connection_session_raw_logs_session_observed_at;
            DROP TABLE connection_session_raw_logs;
            ALTER TABLE connection_session_raw_logs_new RENAME TO connection_session_raw_logs;
            CREATE INDEX connection_session_raw_logs_session_observed_at
                ON connection_session_raw_logs(sessionID, observedAt);
            """)
    }

    /// 取得証跡3テーブルを16bit `pid`・`header`・`headerKey` へ一括再構築し全トリガ・索引を再作成します。
    ///
    /// 責務: `pid_definitions`, `ordered_pids`, `pid_requests` の複合キーとFKを一貫再構築し不変ガードを復元します。
    /// - Parameter database: SQLite接続。
    /// - Throws: 再構築またはトリガ/索引再作成に失敗した場合のGRDBエラー。
    private static func migrateAcquisitionTables(in database: Database) throws {
        try createNewAcquisitionDefinitionAndOrderedTables(in: database)
        try database.execute(
            sql: ConnectionSessionAcquisitionBatchEvidenceSchema.pidRequestsTableSQL(
                tableName: "connection_session_acquisition_pid_requests_new",
                cascadeRawDelete: true
            )
        )
        try copyAcquisitionEvidenceRows(in: database)
        try dropAcquisitionTablesAndGuards(in: database)
        try renameAcquisitionTablesAndRestoreGuards(in: database)
    }

    /// 取得PID定義表と要求順表の再構築先を作成します。
    ///
    /// 責務: `pid` `0...65535` および `header` / `headerKey` を含む複合主キー・外部キーを作成します。
    /// - Parameter database: SQLite接続。
    /// - Throws: テーブル作成に失敗した場合のGRDBエラー。
    private static func createNewAcquisitionDefinitionAndOrderedTables(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE connection_session_acquisition_pid_definitions_new (
                sessionID TEXT NOT NULL
                    REFERENCES connection_session_acquisition_manifests(sessionID) ON DELETE CASCADE,
                service INTEGER NOT NULL CHECK (service BETWEEN 0 AND 255),
                pid INTEGER NOT NULL CHECK (pid BETWEEN 0 AND 65535),
                header INTEGER CHECK (header IS NULL OR (header BETWEEN 0 AND 2047)),
                headerKey INTEGER NOT NULL DEFAULT -1,
                capabilitySupport TEXT NOT NULL
                    CHECK (capabilitySupport IN ('supported', 'unsupported', 'indeterminate')),
                isCollectionEnabled INTEGER NOT NULL CHECK (isCollectionEnabled IN (0, 1)),
                definitionRevision INTEGER NOT NULL CHECK (definitionRevision > 0),
                requiredByteCount INTEGER NOT NULL CHECK (requiredByteCount > 0),
                formulaCanonicalizationVersion INTEGER NOT NULL
                    CHECK (formulaCanonicalizationVersion > 0),
                formulaExpression TEXT NOT NULL CHECK (length(formulaExpression) > 0),
                unit TEXT NOT NULL CHECK (length(unit) > 0),
                validityRangeKind TEXT NOT NULL CHECK (validityRangeKind IN ('notDeclared', 'inclusive')),
                minimumValue REAL,
                maximumValue REAL,
                PRIMARY KEY (sessionID, service, pid, headerKey),
                CHECK (
                    (validityRangeKind = 'notDeclared' AND minimumValue IS NULL AND maximumValue IS NULL)
                    OR
                    (validityRangeKind = 'inclusive'
                        AND minimumValue IS NOT NULL AND maximumValue IS NOT NULL
                        AND typeof(minimumValue) IN ('real', 'integer')
                        AND typeof(maximumValue) IN ('real', 'integer')
                        AND minimumValue BETWEEN -1.7976931348623157e308 AND 1.7976931348623157e308
                        AND maximumValue BETWEEN -1.7976931348623157e308 AND 1.7976931348623157e308
                        AND minimumValue <= maximumValue)
                )
            );
            CREATE TABLE connection_session_acquisition_ordered_pids_new (
                sessionID TEXT NOT NULL,
                ordinal INTEGER NOT NULL CHECK (ordinal >= 0),
                service INTEGER NOT NULL CHECK (service BETWEEN 0 AND 255),
                pid INTEGER NOT NULL CHECK (pid BETWEEN 0 AND 65535),
                header INTEGER CHECK (header IS NULL OR (header BETWEEN 0 AND 2047)),
                headerKey INTEGER NOT NULL DEFAULT -1,
                PRIMARY KEY (sessionID, ordinal),
                UNIQUE (sessionID, service, pid, headerKey),
                FOREIGN KEY (sessionID, service, pid, headerKey)
                    REFERENCES connection_session_acquisition_pid_definitions(sessionID, service, pid, headerKey)
                    ON DELETE CASCADE
            );
            """)
    }

    /// 既存取得証跡3テーブルの行を新テーブルへ複写します。
    ///
    /// 責務: 旧 `v1` 取得定義・要求順・要求証拠を `header = NULL, headerKey = -1` で非破壊移行します。
    /// - Parameter database: SQLite接続。
    /// - Throws: 複写SQLの実行に失敗した場合のGRDBエラー。
    private static func copyAcquisitionEvidenceRows(in database: Database) throws {
        try database.execute(sql: """
            INSERT INTO connection_session_acquisition_pid_definitions_new (
                sessionID, service, pid, header, headerKey, capabilitySupport, isCollectionEnabled,
                definitionRevision, requiredByteCount, formulaCanonicalizationVersion,
                formulaExpression, unit, validityRangeKind, minimumValue, maximumValue
            )
            SELECT
                sessionID, service, pid, NULL, -1, capabilitySupport, isCollectionEnabled,
                definitionRevision, requiredByteCount, formulaCanonicalizationVersion,
                formulaExpression, unit, validityRangeKind, minimumValue, maximumValue
            FROM connection_session_acquisition_pid_definitions;

            INSERT INTO connection_session_acquisition_ordered_pids_new (
                sessionID, ordinal, service, pid, header, headerKey
            )
            SELECT
                sessionID, ordinal, service, pid, NULL, -1
            FROM connection_session_acquisition_ordered_pids;

            INSERT INTO connection_session_acquisition_pid_requests_new (
                sessionID, batchOrdinal, requestOrdinal, manifestPIDOrdinal,
                dispatchState, transportOutcome, valueOutcome, rawSequence,
                elapsedNanoseconds, reasonCode, isSealed
            )
            SELECT
                sessionID, batchOrdinal, requestOrdinal, manifestPIDOrdinal,
                dispatchState, transportOutcome, valueOutcome, rawSequence,
                elapsedNanoseconds, reasonCode, isSealed
            FROM connection_session_acquisition_pid_requests;
            """)
    }

    /// 再構築対象3テーブルの旧表・関連トリガ・索引を削除します。
    ///
    /// 責務: 依存逆順で旧テーブルと旧ガードを除去し、リネーム衝突を防止します。
    /// - Parameter database: SQLite接続。
    /// - Throws: DROP実行に失敗した場合のGRDBエラー。
    private static func dropAcquisitionTablesAndGuards(in database: Database) throws {
        try database.execute(sql: """
            DROP TRIGGER IF EXISTS acquisition_pid_definition_insert_guard;
            DROP TRIGGER IF EXISTS acquisition_pid_definition_update_guard;
            DROP TRIGGER IF EXISTS acquisition_ordered_pid_insert_guard;
            DROP TRIGGER IF EXISTS acquisition_ordered_pid_update_guard;
            DROP TRIGGER IF EXISTS acquisition_request_update_guard;
            DROP TRIGGER IF EXISTS acquisition_completed_batch_guard;
            DROP TRIGGER IF EXISTS acquisition_manifest_update_guard;
            DROP INDEX IF EXISTS acquisition_pid_requests_pid_outcome;
            DROP TABLE connection_session_acquisition_pid_requests;
            DROP TABLE connection_session_acquisition_ordered_pids;
            DROP TABLE connection_session_acquisition_pid_definitions;
            """)
    }

    /// 新テーブルを正式名へリネームし、全トリガ・索引を再作成します。
    ///
    /// 責務: 新テーブル名に対する全トリガと索引を再確立します。
    /// - Parameter database: SQLite接続。
    /// - Throws: リネームまたはガード再作成に失敗した場合のGRDBエラー。
    private static func renameAcquisitionTablesAndRestoreGuards(in database: Database) throws {
        try database.execute(sql: """
            ALTER TABLE connection_session_acquisition_pid_definitions_new
                RENAME TO connection_session_acquisition_pid_definitions;
            ALTER TABLE connection_session_acquisition_ordered_pids_new
                RENAME TO connection_session_acquisition_ordered_pids;
            ALTER TABLE connection_session_acquisition_pid_requests_new
                RENAME TO connection_session_acquisition_pid_requests;
            """)
        try ConnectionSessionAcquisitionEvidenceSchema.createPIDDefinitionAndOrderedPIDGuards(in: database)
        try ProjectZD8DatabaseMigrator.recreateAcquisitionManifestUpdateGuard(in: database)
        try ConnectionSessionAcquisitionBatchEvidenceSchema.createPIDRequestsOutcomeIndex(in: database)
        try ConnectionSessionAcquisitionBatchEvidenceSchema.createPIDRequestUpdateGuard(in: database)
        try ConnectionSessionAcquisitionBatchEvidenceSchema.createCompletedBatchGuard(in: database)
    }

    /// 全テーブルに対して `PRAGMA foreign_key_check` を実行し整合性を検証します。
    ///
    /// 責務: 1件でも外部キー違反が存在する場合にロールバック用の `DatabaseError` を送出します。
    /// - Parameter database: SQLite接続。
    /// - Throws: 外部キー違反が検出された場合の `DatabaseError`。
    private static func verifyForeignKeyIntegrity(in database: Database) throws {
        let violations = try Row.fetchAll(database, sql: "PRAGMA foreign_key_check")
        if !violations.isEmpty {
            throw DatabaseError(
                resultCode: .SQLITE_CONSTRAINT_FOREIGNKEY,
                message: "Foreign key integrity check failed after extended PID schema migration"
            )
        }
    }
}
