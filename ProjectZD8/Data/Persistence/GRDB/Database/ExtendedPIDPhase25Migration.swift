import GRDB

/// Phase 2.5（`originKind` 列追加・独自PID定義・ライブ探索スナップショット・コミュニティ投稿/信頼性キャッシュ）の非破壊スキーマ移行を定義します。
nonisolated enum ExtendedPIDPhase25Migration {
    /// Phase 2.5 で必要となる既存表の列追加および 4 新規テーブルと索引を作成します。
    ///
    /// 責務: `obd_pid_definitions.originKind` 追加と、全 CHECK 制約・複合 PK・索引を備えた 4 表作成を単一移行境界で実行します。
    /// - Parameter database: 移行対象のSQLite接続。
    /// - Throws: DDL実行に失敗した場合のGRDBエラー。
    static func migrate(in database: Database) throws {
        try addOBDPIDDefinitionOriginKindColumn(in: database)
        try createCustomOBDPIDDefinitionsTable(in: database)
        try createPIDDiscoverySnapshotsTable(in: database)
        try createCommunityPIDSubmissionOutboxTable(in: database)
        try createPIDReliabilityCacheTable(in: database)
    }

    /// `obd_pid_definitions` 表へデータ元区分 `originKind` 列を追加します。
    ///
    /// 責務: 既存定義行を `'officialAdmin'` で無破壊互換のまま保持し、許可値 `'officialAdmin'` / `'communityApproved'` を制約します。
    /// クロス列制約（`masterSource` × `originKind`）は Swift 側 `OBDPIDDefinitionRecord.makeDomainDefinition()` で強制します。
    /// - Parameter database: 列を追加するSQLite接続。
    /// - Throws: 列追加に失敗した場合のGRDBエラー。
    private static func addOBDPIDDefinitionOriginKindColumn(in database: Database) throws {
        try database.execute(sql: """
            ALTER TABLE obd_pid_definitions
            ADD COLUMN originKind TEXT NOT NULL DEFAULT 'officialAdmin'
            CHECK (originKind IN ('officialAdmin', 'communityApproved'));
            """)
    }

    /// 端末内独自PID定義と下書き・投稿状態を保持する `custom_obd_pid_definitions` 表を作成します。
    ///
    /// 責務: Service別PID範囲（`0x01`/`0x21` 1バイト、`0x22` 2バイト）、CANヘッダー整合、数式・値域・年式 CHECK および検索索引を作成します。
    /// - Parameter database: テーブルを作成するSQLite接続。
    /// - Throws: テーブルまたは索引の作成に失敗した場合のGRDBエラー。
    private static func createCustomOBDPIDDefinitionsTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE custom_obd_pid_definitions (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) > 0),
                accountIdentifier TEXT NOT NULL CHECK (length(accountIdentifier) > 0),
                vehicleID TEXT,
                definitionKey TEXT NOT NULL CHECK (length(definitionKey) > 0),
                service INTEGER NOT NULL CHECK (service IN (1, 33, 34)),
                pid INTEGER NOT NULL CHECK (pid BETWEEN 0 AND 65535),
                header INTEGER CHECK (header IS NULL OR (header BETWEEN 0 AND 2047)),
                headerKey INTEGER NOT NULL DEFAULT -1 CHECK (headerKey = COALESCE(header, -1)),
                responseHeader INTEGER CHECK (responseHeader IS NULL OR (responseHeader BETWEEN 0 AND 2047)),
                responseHeaderKey INTEGER NOT NULL DEFAULT -1 CHECK (responseHeaderKey = COALESCE(responseHeader, -1)),
                vehicleModelCode TEXT,
                canonicalMetricKey TEXT,
                category TEXT CHECK (
                    category IS NULL OR category IN (
                        'engine', 'thermalManagement', 'drivetrain', 'drivingBehavior', 'electrical'
                    )
                ),
                transmissionType TEXT NOT NULL DEFAULT 'ANY'
                    CHECK (transmissionType IN ('ANY', 'AT', 'MT', 'CVT')),
                modelYearFrom INTEGER,
                modelYearTo INTEGER,
                vinPrefix TEXT,
                displayName TEXT NOT NULL CHECK (length(displayName) BETWEEN 1 AND 64),
                notes TEXT NOT NULL DEFAULT '' CHECK (length(notes) <= 280),
                requiredByteCount INTEGER CHECK (requiredByteCount IS NULL OR (requiredByteCount BETWEEN 1 AND 8)),
                formula TEXT,
                unit TEXT NOT NULL CHECK (length(unit) <= 32),
                minimumValue DOUBLE,
                maximumValue DOUBLE,
                pollingTier TEXT NOT NULL DEFAULT 'normal'
                    CHECK (pollingTier IN ('high', 'normal', 'low')),
                originKind TEXT NOT NULL DEFAULT 'localCustom'
                    CHECK (originKind IN ('localCustom')),
                sourceURI TEXT NOT NULL DEFAULT 'projectzd8://custom-local'
                    CHECK (length(sourceURI) > 0),
                revision INTEGER NOT NULL DEFAULT 1 CHECK (revision >= 1),
                sampleHexPayload BLOB NOT NULL,
                isDraft INTEGER NOT NULL DEFAULT 1 CHECK (isDraft IN (0, 1)),
                communitySubmissionStatus TEXT NOT NULL DEFAULT 'notSubmitted'
                    CHECK (communitySubmissionStatus IN ('notSubmitted', 'pending', 'approved', 'rejected')),
                communityRecordName TEXT,
                updatedAt DATETIME NOT NULL,
                deletedAt DATETIME,
                CHECK ((service IN (1, 33) AND pid BETWEEN 0 AND 255) OR (service = 34 AND pid BETWEEN 0 AND 65535)),
                CHECK ((header IS NULL AND vehicleModelCode IS NULL) OR (header IS NOT NULL AND vehicleModelCode IS NOT NULL)),
                CHECK (
                    (requiredByteCount IS NULL AND formula IS NULL)
                    OR (requiredByteCount IS NOT NULL AND formula IS NOT NULL AND length(formula) > 0)
                ),
                CHECK (
                    (minimumValue IS NULL AND maximumValue IS NULL)
                    OR (minimumValue IS NOT NULL AND maximumValue IS NOT NULL AND minimumValue <= maximumValue)
                ),
                CHECK (modelYearFrom IS NULL OR modelYearTo IS NULL OR modelYearFrom <= modelYearTo)
            );
            CREATE INDEX custom_obd_pid_definitions_account_vehicle_deleted
                ON custom_obd_pid_definitions(accountIdentifier, vehicleID, deletedAt);
            CREATE INDEX custom_obd_pid_definitions_account_definition_key
                ON custom_obd_pid_definitions(accountIdentifier, definitionKey);
            """)
    }

    /// ライブ探索の変化統計とサンプリング選択スナップショットを保持する `pid_discovery_snapshots` 表を作成します。
    ///
    /// 責務: `accountIdentifier` を含む複合主キー、11bit CANヘッダー整合、Service別PID範囲制約を備えたテーブルを作成します。
    /// - Parameter database: テーブルを作成するSQLite接続。
    /// - Throws: テーブル作成に失敗した場合のGRDBエラー。
    private static func createPIDDiscoverySnapshotsTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE pid_discovery_snapshots (
                accountIdentifier TEXT NOT NULL CHECK (length(accountIdentifier) > 0),
                vehicleID TEXT NOT NULL CHECK (length(vehicleID) > 0),
                service INTEGER NOT NULL CHECK (service IN (1, 33, 34)),
                pid INTEGER NOT NULL CHECK (pid BETWEEN 0 AND 65535),
                header INTEGER CHECK (header IS NULL OR (header BETWEEN 0 AND 2047)),
                headerKey INTEGER NOT NULL DEFAULT -1 CHECK (headerKey = COALESCE(header, -1)),
                responseHeader INTEGER CHECK (responseHeader IS NULL OR (responseHeader BETWEEN 0 AND 2047)),
                responseHeaderKey INTEGER NOT NULL DEFAULT -1 CHECK (responseHeaderKey = COALESCE(responseHeader, -1)),
                distinctValueCount INTEGER NOT NULL CHECK (distinctValueCount >= 0),
                changeCount INTEGER NOT NULL CHECK (changeCount >= 0),
                sampleCount INTEGER NOT NULL CHECK (sampleCount >= 0),
                latestHexPayload BLOB NOT NULL,
                isSelectedForSampling INTEGER NOT NULL DEFAULT 0 CHECK (isSelectedForSampling IN (0, 1)),
                lastObservedAt DATETIME NOT NULL,
                PRIMARY KEY (accountIdentifier, vehicleID, service, pid, headerKey, responseHeaderKey),
                CHECK ((service IN (1, 33) AND pid BETWEEN 0 AND 255) OR (service = 34 AND pid BETWEEN 0 AND 65535))
            );
            """)
    }

    /// コミュニティ投稿・信頼性報告の送信アウトボックス `community_pid_submission_outbox` 表を作成します。
    ///
    /// 責務: 投稿時 `customPIDID` 非NULL制約、状態CHECK、クラッシュ復旧および削除連動用索引を作成します。
    /// - Parameter database: テーブルを作成するSQLite接続。
    /// - Throws: テーブルまたは索引の作成に失敗した場合のGRDBエラー。
    private static func createCommunityPIDSubmissionOutboxTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE community_pid_submission_outbox (
                id TEXT PRIMARY KEY NOT NULL CHECK (length(id) > 0),
                accountIdentifier TEXT NOT NULL CHECK (length(accountIdentifier) > 0),
                customPIDID TEXT,
                kind TEXT NOT NULL CHECK (kind IN ('submission', 'report')),
                submissionDigest TEXT NOT NULL CHECK (length(submissionDigest) > 0),
                recordName TEXT NOT NULL CHECK (length(recordName) > 0),
                payloadData BLOB NOT NULL,
                status TEXT NOT NULL CHECK (status IN ('queued', 'uploading', 'sent', 'failed')),
                retryCount INTEGER NOT NULL DEFAULT 0 CHECK (retryCount >= 0),
                lastError TEXT,
                createdAt DATETIME NOT NULL,
                updatedAt DATETIME NOT NULL,
                CHECK (kind != 'submission' OR (customPIDID IS NOT NULL AND length(customPIDID) > 0))
            );
            CREATE INDEX community_pid_submission_outbox_account_custom_status
                ON community_pid_submission_outbox(accountIdentifier, customPIDID, status);
            CREATE INDEX community_pid_submission_outbox_account_status_updated
                ON community_pid_submission_outbox(accountIdentifier, status, updatedAt);
            """)
    }

    /// コミュニティ投稿・信頼性報告のオフラインキャッシュ `pid_reliability_cache` 表を作成します。
    ///
    /// 責務: アカウント分離された公開キャッシュ保持テーブルと型式/TTL・定義キー検索索引を作成します。
    /// - Parameter database: テーブルを作成するSQLite接続。
    /// - Throws: テーブルまたは索引の作成に失敗した場合のGRDBエラー。
    private static func createPIDReliabilityCacheTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE pid_reliability_cache (
                recordName TEXT PRIMARY KEY NOT NULL CHECK (length(recordName) > 0),
                accountIdentifier TEXT NOT NULL CHECK (length(accountIdentifier) > 0),
                recordKind TEXT NOT NULL CHECK (recordKind IN ('submission', 'report')),
                vehicleModelCode TEXT NOT NULL,
                definitionKey TEXT NOT NULL,
                payloadData BLOB NOT NULL,
                fetchedAt DATETIME NOT NULL,
                expiresAt DATETIME NOT NULL
            );
            CREATE INDEX pid_reliability_cache_account_model_expires
                ON pid_reliability_cache(accountIdentifier, vehicleModelCode, expiresAt);
            CREATE INDEX pid_reliability_cache_account_definition
                ON pid_reliability_cache(accountIdentifier, definitionKey);
            """)
    }
}
