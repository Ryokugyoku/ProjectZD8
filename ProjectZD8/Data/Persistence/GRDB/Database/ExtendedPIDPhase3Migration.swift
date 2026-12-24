import GRDB

/// Phase 3（共通指標手動採用元・PID定義5系統カテゴリ・セッション負荷要約）の非破壊スキーマ移行を定義します。
nonisolated enum ExtendedPIDPhase3Migration {
    /// Phase 3 で必要となるテーブル新設およびローカル専用列の追加を実行します。
    ///
    /// 責務: `vehicle_pid_metric_preferences` 新設、`obd_pid_definitions.category` 追加、
    /// `connection_sessions` の負荷要約ローカル列追加を単一移行境界で適用します。
    /// - Parameter database: 移行対象のSQLite接続。
    /// - Throws: DDL実行に失敗した場合のGRDBエラー。
    static func migrate(in database: Database) throws {
        try createVehiclePIDMetricPreferences(in: database)
        try addOBDPIDDefinitionCategoryColumn(in: database)
        try addConnectionSessionAcquisitionLoadColumns(in: database)
    }

    /// 車両単位の共通指標手動採用元を保持する表を作成します。
    ///
    /// 責務: `(vehicleID, canonicalMetricKey)` 複合主キーと16bit `preferredPID`・11bit `preferredHeader` 制約を持つ表を作成します。
    /// - Parameter database: テーブルを作成するSQLite接続。
    /// - Throws: テーブル作成に失敗した場合のGRDBエラー。
    private static func createVehiclePIDMetricPreferences(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE vehicle_pid_metric_preferences (
                vehicleID TEXT NOT NULL COLLATE NOCASE,
                canonicalMetricKey TEXT NOT NULL CHECK (length(trim(canonicalMetricKey)) > 0),
                preferredService INTEGER NOT NULL CHECK (preferredService BETWEEN 0 AND 255),
                preferredPID INTEGER NOT NULL CHECK (preferredPID BETWEEN 0 AND 65535),
                preferredHeader INTEGER CHECK (preferredHeader IS NULL OR (preferredHeader BETWEEN 0 AND 2047)),
                updatedAt DATETIME NOT NULL,
                PRIMARY KEY (vehicleID, canonicalMetricKey)
            );
            """)
    }

    /// `obd_pid_definitions` 表へ5系統カテゴリ列を追加します。
    ///
    /// 責務: 既存定義行を変更せず、NULL許容の `category` 文字列列を追加します。
    /// - Parameter database: 列を追加するSQLite接続。
    /// - Throws: 列追加に失敗した場合のGRDBエラー。
    private static func addOBDPIDDefinitionCategoryColumn(in database: Database) throws {
        try database.execute(sql: """
            ALTER TABLE obd_pid_definitions ADD COLUMN category TEXT;
            """)
    }

    /// `connection_sessions` 表へローカル専用の取得負荷要約列群を追加します。
    ///
    /// 責務: CloudKit同期対象外のローカル振り返り用負荷要約フィールドをNULL許容列として追加します。
    /// - Parameter database: 列を追加するSQLite接続。
    /// - Throws: 列追加に失敗した場合のGRDBエラー。
    private static func addConnectionSessionAcquisitionLoadColumns(in database: Database) throws {
        try database.execute(sql: """
            ALTER TABLE connection_sessions ADD COLUMN acquisitionLoadValidElapsedSeconds DOUBLE
                CHECK (acquisitionLoadValidElapsedSeconds IS NULL OR acquisitionLoadValidElapsedSeconds >= 0);
            ALTER TABLE connection_sessions ADD COLUMN acquisitionLoadCompletedBatchCount INTEGER
                CHECK (acquisitionLoadCompletedBatchCount IS NULL OR acquisitionLoadCompletedBatchCount >= 0);
            ALTER TABLE connection_sessions ADD COLUMN acquisitionLoadAverageRoundDurationSeconds DOUBLE
                CHECK (acquisitionLoadAverageRoundDurationSeconds IS NULL OR acquisitionLoadAverageRoundDurationSeconds >= 0);
            ALTER TABLE connection_sessions ADD COLUMN acquisitionLoadEffectiveStandardHighRateHz DOUBLE
                CHECK (acquisitionLoadEffectiveStandardHighRateHz IS NULL OR acquisitionLoadEffectiveStandardHighRateHz >= 0);
            ALTER TABLE connection_sessions ADD COLUMN acquisitionLoadHasExtendedHeaderPID INTEGER
                CHECK (acquisitionLoadHasExtendedHeaderPID IS NULL OR acquisitionLoadHasExtendedHeaderPID IN (0, 1));
            ALTER TABLE connection_sessions ADD COLUMN acquisitionLoadActivePIDCount INTEGER
                CHECK (acquisitionLoadActivePIDCount IS NULL OR acquisitionLoadActivePIDCount >= 0);
            ALTER TABLE connection_sessions ADD COLUMN acquisitionLoadHighFrequencyPIDCount INTEGER
                CHECK (acquisitionLoadHighFrequencyPIDCount IS NULL OR acquisitionLoadHighFrequencyPIDCount >= 0);
            ALTER TABLE connection_sessions ADD COLUMN acquisitionLoadIsRateDegradedOrHighLoad INTEGER
                CHECK (acquisitionLoadIsRateDegradedOrHighLoad IS NULL OR acquisitionLoadIsRateDegradedOrHighLoad IN (0, 1));
            """)
    }
}
