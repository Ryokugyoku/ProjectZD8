import GRDB

/// 解析結果の端末ローカル永続キャッシュ用SQLiteテーブルを定義します。
nonisolated enum AnalysisSessionCacheSchema {
    /// 全体解析ハブ用キャッシュテーブル名です。
    static let workspaceCacheTableName = "analysis_workspace_session_caches"

    /// 単一セッション解析用キャッシュテーブル名です。
    static let singleSessionCacheTableName = "session_log_analysis_caches"

    /// 全体解析ハブ用キャッシュのアカウント・最終アクセス時刻索引名です。
    static let workspaceCacheAccountAccessedIndexName = "analysis_workspace_session_caches_account_accessed"

    /// 単一セッション解析用キャッシュのアカウント・最終アクセス時刻索引名です。
    static let singleSessionCacheAccountAccessedIndexName = "session_log_analysis_caches_account_accessed"

    /// 全体解析ハブおよび単一セッション解析の永続キャッシュテーブルを追加します。
    ///
    /// 責務: 既存テーブルを変更せず、`connection_sessions` 削除に連動する `ON DELETE CASCADE` 付きの
    /// 2種の解析キャッシュテーブルと検索索引を作成します。
    /// - Parameter database: テーブルを追加するSQLite接続。
    /// - Throws: テーブルまたは索引の作成に失敗した場合のGRDBエラー。
    static func create(in database: Database) throws {
        try createWorkspaceSessionCachesTable(in: database)
        try createSingleSessionAnalysisCachesTable(in: database)
    }

    /// 全体解析ハブ用キャッシュテーブルと索引を作成します。
    ///
    /// 責務: セッション単位の指紋JSONとLZFSE圧縮中間データBLOB、アカウント別アクセス時刻索引を1件作成します。
    /// - Parameter database: テーブルを作成するSQLite接続。
    /// - Throws: テーブルまたは索引の作成に失敗した場合のGRDBエラー。
    private static func createWorkspaceSessionCachesTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE \(workspaceCacheTableName) (
                sessionID TEXT PRIMARY KEY NOT NULL
                    REFERENCES connection_sessions(id) ON DELETE CASCADE,
                accountIdentifier TEXT NOT NULL CHECK (length(accountIdentifier) > 0),
                schemaVersion INTEGER NOT NULL CHECK (schemaVersion >= 1),
                fingerprintJSON TEXT NOT NULL CHECK (length(fingerprintJSON) > 0),
                payloadBLOB BLOB NOT NULL,
                updatedAtMicroseconds INTEGER NOT NULL,
                lastAccessedAtMicroseconds INTEGER NOT NULL
            );
            CREATE INDEX \(workspaceCacheAccountAccessedIndexName)
                ON \(workspaceCacheTableName)(accountIdentifier, lastAccessedAtMicroseconds);
            """)
    }

    /// 単一セッション解析用キャッシュテーブルと索引を作成します。
    ///
    /// 責務: 単一セッションの解析スナップショットBLOBとLRU剪定用 `byteSize`・最終アクセス時刻索引を作成します。
    /// - Parameter database: テーブルを作成するSQLite接続。
    /// - Throws: テーブルまたは索引の作成に失敗した場合のGRDBエラー。
    private static func createSingleSessionAnalysisCachesTable(in database: Database) throws {
        try database.execute(sql: """
            CREATE TABLE \(singleSessionCacheTableName) (
                sessionID TEXT PRIMARY KEY NOT NULL
                    REFERENCES connection_sessions(id) ON DELETE CASCADE,
                accountIdentifier TEXT NOT NULL CHECK (length(accountIdentifier) > 0),
                schemaVersion INTEGER NOT NULL CHECK (schemaVersion >= 1),
                cacheKeyDigest TEXT NOT NULL CHECK (length(cacheKeyDigest) > 0),
                payloadBLOB BLOB NOT NULL,
                byteSize INTEGER NOT NULL CHECK (byteSize >= 0),
                updatedAtMicroseconds INTEGER NOT NULL,
                lastAccessedAtMicroseconds INTEGER NOT NULL
            );
            CREATE INDEX \(singleSessionCacheAccountAccessedIndexName)
                ON \(singleSessionCacheTableName)(accountIdentifier, lastAccessedAtMicroseconds);
            """)
    }
}
