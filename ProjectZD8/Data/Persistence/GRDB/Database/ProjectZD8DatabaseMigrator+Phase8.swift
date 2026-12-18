import GRDB

extension ProjectZD8DatabaseMigrator {
    /// 走行環境スナップショット表とサンプル表を追加します。
    ///
    /// 責務: 既存の行を変更せず、セッション削除で連動して消える環境スナップショット表・サンプル表・索引を作成し、
    /// 外部キー整合性を検証します。
    /// - Parameter database: テーブルを追加する SQLite 接続。
    /// - Throws: テーブル・索引作成の失敗、または `PRAGMA foreign_key_check` で違反が検出された場合の GRDB エラー。
    nonisolated static func addDrivingEnvironmentSnapshots(in database: Database) throws {
        try createDrivingEnvironmentSnapshotsTable(in: database)
        try createDrivingEnvironmentSamplesTable(in: database)
        try verifyDrivingEnvironmentForeignKeys(on: "driving_environment_snapshots", in: database)
        try verifyDrivingEnvironmentForeignKeys(on: "driving_environment_samples", in: database)
    }

    /// 走行環境スナップショットの親表とアカウント索引を作成します。
    ///
    /// 責務: 接続セッションへ `ON DELETE CASCADE` で従属するスナップショット表と未同期検索索引を作成します。
    /// - Parameter database: テーブルを追加する SQLite 接続。
    /// - Throws: テーブルまたは索引の作成に失敗した場合の GRDB エラー。
    nonisolated private static func createDrivingEnvironmentSnapshotsTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE driving_environment_snapshots (
                sessionID TEXT PRIMARY KEY NOT NULL
                    REFERENCES connection_sessions(id) ON DELETE CASCADE,
                accountIdentifier TEXT NOT NULL CHECK (length(accountIdentifier) > 0),
                fetchedAtMicroseconds INTEGER NOT NULL,
                samplingStrategy TEXT NOT NULL,
                totalDistanceMeters REAL NOT NULL CHECK (totalDistanceMeters >= 0),
                pendingRemoteUpload INTEGER NOT NULL DEFAULT 1 CHECK (pendingRemoteUpload IN (0, 1))
            );
            CREATE INDEX idx_driving_environment_snapshots_account
                ON driving_environment_snapshots(accountIdentifier, pendingRemoteUpload);
            """)
    }

    /// サンプリング地点ごとの走行環境観測サンプル表を作成します。
    ///
    /// 責務: スナップショット表へ `ON DELETE CASCADE` で従属する観測地点表を作成します。
    /// - Parameter database: テーブルを追加する SQLite 接続。
    /// - Throws: テーブルの作成に失敗した場合の GRDB エラー。
    nonisolated private static func createDrivingEnvironmentSamplesTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE driving_environment_samples (
                sessionID TEXT NOT NULL
                    REFERENCES driving_environment_snapshots(sessionID) ON DELETE CASCADE,
                sequence INTEGER NOT NULL CHECK (sequence >= 0),
                latitude REAL NOT NULL,
                longitude REAL NOT NULL,
                observedAtMicroseconds INTEGER NOT NULL,
                distanceFromStartMeters REAL NOT NULL,
                headingDegrees REAL,
                temperatureCelsius REAL,
                humidityRatio REAL,
                pressureHectopascals REAL,
                precipitationIntensityMillimetersPerHour REAL,
                windSpeedMetersPerSecond REAL,
                windDirectionDegrees REAL,
                conditionCode TEXT,
                symbolName TEXT,
                headwindMetersPerSecond REAL,
                crosswindMetersPerSecond REAL,
                relativeAngleDegrees REAL,
                PRIMARY KEY (sessionID, sequence)
            );
            """)
    }

    /// 指定テーブルに対する SQLite 外部キー整合チェックを実行します。
    ///
    /// 責務: `PRAGMA foreign_key_check` が 1 行でも違反を返した場合にエラーを送出して移行をロールバックさせます。
    /// - Parameters:
    ///   - table: 検証するテーブル名。
    ///   - database: 検証を実行する SQLite 接続。
    /// - Throws: 外部キー違反が存在する場合の `DatabaseError`。
    nonisolated private static func verifyDrivingEnvironmentForeignKeys(on table: String, in database: Database) throws {
        let violations = try Row.fetchAll(database, sql: "PRAGMA foreign_key_check(\(table))")
        if !violations.isEmpty {
            throw DatabaseError(
                resultCode: .SQLITE_CONSTRAINT_FOREIGNKEY,
                message: "Foreign key check failed on \(table)"
            )
        }
    }
}
