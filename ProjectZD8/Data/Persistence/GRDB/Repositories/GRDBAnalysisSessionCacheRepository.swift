import Foundation
import GRDB
import ZD8Domain

/// GRDB/SQLite へ全体解析ハブおよび単一セッション解析の永続キャッシュを保存・検索・削除します。
///
/// すべての DB 操作は呼び出し元アクターをブロックしないようバックグラウンドタスクで直列実行し、
/// 親接続セッションの所有アカウント一致検証・LZFSE圧縮・400件チャンク読込・LRU剪定・破損行破棄を担います。
nonisolated final class GRDBAnalysisSessionCacheRepository: AnalysisSessionCachePort {
    /// 単一セッションキャッシュ保持件数の既定上限です。
    static let defaultMaxSingleSessionCount = 30
    /// 単一セッションキャッシュ合計バイト数の既定上限（50MB）です。
    static let defaultMaxSingleSessionTotalBytes = 50 * 1024 * 1024
    /// SQLite バインド変数上限を考慮した 1 クエリあたりのセッション ID チャンク上限です。
    private static let sessionQueryChunkSize = 400

    /// 全体解析ハブキャッシュのアップサートSQLです。
    private static let upsertWorkspaceSQL = """
        INSERT INTO \(AnalysisSessionCacheSchema.workspaceCacheTableName) (
            sessionID, accountIdentifier, schemaVersion, fingerprintJSON, payloadBLOB, updatedAtMicroseconds, lastAccessedAtMicroseconds
        ) VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(sessionID) DO UPDATE SET
            accountIdentifier = excluded.accountIdentifier, schemaVersion = excluded.schemaVersion,
            fingerprintJSON = excluded.fingerprintJSON, payloadBLOB = excluded.payloadBLOB,
            updatedAtMicroseconds = excluded.updatedAtMicroseconds, lastAccessedAtMicroseconds = excluded.lastAccessedAtMicroseconds
        """

    /// 単一セッションキャッシュのアップサートSQLです。
    private static let upsertSingleSessionSQL = """
        INSERT INTO \(AnalysisSessionCacheSchema.singleSessionCacheTableName) (
            sessionID, accountIdentifier, schemaVersion, cacheKeyDigest, payloadBLOB, byteSize, updatedAtMicroseconds, lastAccessedAtMicroseconds
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(sessionID) DO UPDATE SET
            accountIdentifier = excluded.accountIdentifier, schemaVersion = excluded.schemaVersion,
            cacheKeyDigest = excluded.cacheKeyDigest, payloadBLOB = excluded.payloadBLOB, byteSize = excluded.byteSize,
            updatedAtMicroseconds = excluded.updatedAtMicroseconds, lastAccessedAtMicroseconds = excluded.lastAccessedAtMicroseconds
        """

    /// 全体解析ハブキャッシュの行読取用投影です。
    private struct WorkspaceReadResult {
        var payloads: [ConnectionSessionID: AnalysisWorkspaceCachePayload] = [:]
        var invalidKeys: [String] = []
        var validKeys: [String] = []
    }

    /// 全体解析ハブキャッシュの圧縮済み書込用投影です。
    private struct PreparedWorkspaceEntry {
        let sessionKey: String
        let fingerprintJSON: String
        let compressedBLOB: Data
    }

    /// 単一セッションキャッシュ読取行の投影です。
    private struct SingleSessionReadRow {
        let schemaVersion: Int
        let cacheKeyDigest: String
        let payloadBLOB: Data
    }

    /// LRU 剪定判定用の行投影です。
    private struct SingleSessionPruneCandidate {
        let sessionKey: String
        let byteSize: Int
    }

    /// SQLite の直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue
    /// 単一セッションキャッシュの最大保持件数です。
    private let maxSingleSessionCount: Int
    /// 単一セッションキャッシュの最大合計バイト数（圧縮後 `byteSize` 合計）です。
    private let maxSingleSessionTotalBytes: Int
    /// アクセス・更新時刻を記録する現在日時プロバイダです。
    private let now: @Sendable () -> Date

    /// 指定 DB Queue へ Migration を適用してキャッシュ Repository を生成します。
    ///
    /// 責務: SQLite 接続を最新スキーマへ移行し、LRU 上限値と時刻プロバイダを初期化します。
    /// - Parameters:
    ///   - databaseQueue: 解析キャッシュを保存する DB Queue。
    ///   - maxSingleSessionCount: 単一セッションキャッシュ保持件数上限（1 未満は 1 に丸めます）。
    ///   - maxSingleSessionTotalBytes: 単一セッションキャッシュ合計サイズ上限（0 未満は 0 に丸めます）。
    ///   - now: タイムスタンプ生成処理。既定は `Date.init`。
    /// - Throws: Migration を完了できない場合の GRDB エラー。
    init(
        databaseQueue: DatabaseQueue,
        maxSingleSessionCount: Int = defaultMaxSingleSessionCount,
        maxSingleSessionTotalBytes: Int = defaultMaxSingleSessionTotalBytes,
        now: @escaping @Sendable () -> Date = Date.init
    ) throws {
        self.databaseQueue = databaseQueue
        self.maxSingleSessionCount = max(1, maxSingleSessionCount)
        self.maxSingleSessionTotalBytes = max(0, maxSingleSessionTotalBytes)
        self.now = now
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定セッション群の全体解析ハブキャッシュをチャンク一括読込で復元します。
    ///
    /// 責務: 400件チャンクの読取トランザクションでアカウントと版が一致する行を展開し、
    /// 版不一致・破損BLOBを別トランザクションで破棄した上で有効行のみ返します。
    func loadWorkspaceSessions(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String,
        schemaVersion: Int
    ) async throws -> [ConnectionSessionID: AnalysisWorkspaceCachePayload] {
        guard !accountIdentifier.isEmpty, schemaVersion >= 1 else { return [:] }
        let uniqueKeys = Self.normalizedUniqueKeys(for: sessionIDs)
        guard !uniqueKeys.isEmpty else { return [:] }

        return try await runDetached { [databaseQueue, now] in
            let readResult = try await databaseQueue.read { database in
                var aggregated = WorkspaceReadResult()
                for start in stride(from: 0, to: uniqueKeys.count, by: Self.sessionQueryChunkSize) {
                    let end = min(start + Self.sessionQueryChunkSize, uniqueKeys.count)
                    try Self.collectWorkspaceChunk(
                        sessionKeys: Array(uniqueKeys[start..<end]), accountIdentifier: accountIdentifier,
                        expectedSchemaVersion: schemaVersion, in: database, into: &aggregated
                    )
                }
                return aggregated
            }
            await Self.applyWorkspaceReadSideEffects(
                invalidKeys: readResult.invalidKeys, validKeys: readResult.validKeys,
                accountIdentifier: accountIdentifier, databaseQueue: databaseQueue, now: now
            )
            return readResult.payloads
        }
    }

    /// 指定セッション群の全体解析ハブキャッシュを保存・更新します。
    ///
    /// 責務: ペイロードをLZFSE圧縮した上で、同一書込みトランザクション内で親セッション所有アカウント一致を検証してupsertします。
    func upsertWorkspaceSessions(
        _ sessions: [AnalysisWorkspaceCachePayload],
        accountIdentifier: String,
        schemaVersion: Int
    ) async throws {
        guard !sessions.isEmpty else { return }
        guard !accountIdentifier.isEmpty, schemaVersion >= 1 else {
            throw ConnectionSessionRepositoryError.invalidState
        }

        try await runDetached { [databaseQueue, now] in
            let preparedEntries = try sessions.map { entry -> PreparedWorkspaceEntry in
                guard !entry.fingerprintJSON.isEmpty else {
                    throw ConnectionSessionRepositoryError.invalidState
                }
                return PreparedWorkspaceEntry(
                    sessionKey: entry.sessionID.rawValue.uuidString.lowercased(),
                    fingerprintJSON: entry.fingerprintJSON,
                    compressedBLOB: try AnalysisSessionCacheCodec.compress(entry.payloadData)
                )
            }
            let timestamp = try ConnectionSessionMicrosecondTimestamp.microseconds(for: now())

            try await databaseQueue.write { database in
                for entry in preparedEntries {
                    try Self.verifyParentSession(sessionKey: entry.sessionKey, accountIdentifier: accountIdentifier, in: database)
                    try database.execute(
                        sql: Self.upsertWorkspaceSQL,
                        arguments: [
                            entry.sessionKey, accountIdentifier, schemaVersion,
                            entry.fingerprintJSON, entry.compressedBLOB, timestamp, timestamp
                        ]
                    )
                }
            }
        }
    }

    /// 単一セッション解析のスナップショットキャッシュを読み込みます。
    ///
    /// 責務: アカウント・版・ダイジェスト一致とLZFSE展開に成功した場合のみアクセス時刻を更新して返し、
    /// 不一致・破損時は2段階手順で該当行を破棄して `nil` を返します。
    func loadSingleSessionAnalysis(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        schemaVersion: Int,
        expectedCacheKeyDigest: String
    ) async throws -> Data? {
        guard !accountIdentifier.isEmpty, schemaVersion >= 1, !expectedCacheKeyDigest.isEmpty else {
            return nil
        }
        let sessionKey = sessionID.rawValue.uuidString.lowercased()

        return try await runDetached { [databaseQueue, now] in
            let row = try await databaseQueue.read { database -> SingleSessionReadRow? in
                guard let fetched = try Row.fetchOne(
                    database,
                    sql: """
                        SELECT schemaVersion, cacheKeyDigest, payloadBLOB
                        FROM \(AnalysisSessionCacheSchema.singleSessionCacheTableName)
                        WHERE sessionID = ? AND accountIdentifier = ?
                        """,
                    arguments: [sessionKey, accountIdentifier]
                ) else {
                    return nil
                }
                return SingleSessionReadRow(
                    schemaVersion: fetched["schemaVersion"],
                    cacheKeyDigest: fetched["cacheKeyDigest"],
                    payloadBLOB: fetched["payloadBLOB"]
                )
            }
            guard let row else { return nil }
            let matchesHeader = row.schemaVersion == schemaVersion && row.cacheKeyDigest == expectedCacheKeyDigest
            if matchesHeader, let decompressed = try? AnalysisSessionCacheCodec.decompress(row.payloadBLOB) {
                if let timestamp = try? ConnectionSessionMicrosecondTimestamp.microseconds(for: now()) {
                    try? await databaseQueue.write { database in
                        let sql = """
                            UPDATE \(AnalysisSessionCacheSchema.singleSessionCacheTableName)
                            SET lastAccessedAtMicroseconds = ? WHERE sessionID = ? AND accountIdentifier = ?
                            """
                        try database.execute(sql: sql, arguments: [timestamp, sessionKey, accountIdentifier])
                    }
                }
                return decompressed
            }
            try? await databaseQueue.write { database in
                try Self.deleteRows(
                    in: AnalysisSessionCacheSchema.singleSessionCacheTableName,
                    sessionKeys: [sessionKey], accountIdentifier: accountIdentifier, database: database
                )
            }
            return nil
        }
    }

    /// 単一セッション解析のスナップショットキャッシュを保存します。
    ///
    /// 責務: 圧縮後 `byteSize` が上限を超える場合は保存をスキップし、
    /// 上限内であれば親セッション所有者検証と保存の後にLRU剪定を実行します。
    func saveSingleSessionAnalysis(
        _ payloadData: Data,
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        schemaVersion: Int,
        cacheKeyDigest: String
    ) async throws {
        guard !accountIdentifier.isEmpty, schemaVersion >= 1, !cacheKeyDigest.isEmpty else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        let sessionKey = sessionID.rawValue.uuidString.lowercased()

        try await runDetached { [databaseQueue, maxSingleSessionCount, maxSingleSessionTotalBytes, now] in
            let compressedBLOB = try AnalysisSessionCacheCodec.compress(payloadData)
            let byteSize = compressedBLOB.count
            guard byteSize <= maxSingleSessionTotalBytes else { return }
            let timestamp = try ConnectionSessionMicrosecondTimestamp.microseconds(for: now())

            try await databaseQueue.write { database in
                try Self.verifyParentSession(sessionKey: sessionKey, accountIdentifier: accountIdentifier, in: database)
                try database.execute(
                    sql: Self.upsertSingleSessionSQL,
                    arguments: [
                        sessionKey, accountIdentifier, schemaVersion,
                        cacheKeyDigest, compressedBLOB, byteSize, timestamp, timestamp
                    ]
                )
                try Self.pruneSingleSessionCaches(
                    accountIdentifier: accountIdentifier, maxCount: maxSingleSessionCount,
                    maxTotalBytes: maxSingleSessionTotalBytes, in: database
                )
            }
        }
    }

    /// 指定セッション群の両キャッシュを削除します。
    ///
    /// 責務: 対象アカウントが所有する全体解析ハブ・単一セッション双方のキャッシュ行を削除します。
    func deleteCaches(for sessionIDs: [ConnectionSessionID], accountIdentifier: String) async throws {
        guard !accountIdentifier.isEmpty else { return }
        let uniqueKeys = Self.normalizedUniqueKeys(for: sessionIDs)
        guard !uniqueKeys.isEmpty else { return }

        try await runDetached { [databaseQueue] in
            try await databaseQueue.write { database in
                try Self.deleteRows(
                    in: AnalysisSessionCacheSchema.workspaceCacheTableName,
                    sessionKeys: uniqueKeys, accountIdentifier: accountIdentifier, database: database
                )
                try Self.deleteRows(
                    in: AnalysisSessionCacheSchema.singleSessionCacheTableName,
                    sessionKeys: uniqueKeys, accountIdentifier: accountIdentifier, database: database
                )
            }
        }
    }

    /// 指定アカウントに紐づく全解析キャッシュを削除します。
    ///
    /// 責務: 対象アカウントが所有する全体解析ハブ・単一セッション双方の全キャッシュ行を消去します。
    func deleteAllCaches(for accountIdentifier: String) async throws {
        guard !accountIdentifier.isEmpty else { return }

        try await runDetached { [databaseQueue] in
            try await databaseQueue.write { database in
                try database.execute(
                    sql: "DELETE FROM \(AnalysisSessionCacheSchema.workspaceCacheTableName) WHERE accountIdentifier = ?",
                    arguments: [accountIdentifier]
                )
                try database.execute(
                    sql: "DELETE FROM \(AnalysisSessionCacheSchema.singleSessionCacheTableName) WHERE accountIdentifier = ?",
                    arguments: [accountIdentifier]
                )
            }
        }
    }

    /// 1チャンク分の全体解析ハブキャッシュ行を読み取り、有効行と破損行へ振り分けます。
    ///
    /// 責務: `IN (...)` クエリで取得した行の版・指紋・LZFSE展開を検証し、復元結果と後処理対象リストへ追記します。
    private static func collectWorkspaceChunk(
        sessionKeys: [String],
        accountIdentifier: String,
        expectedSchemaVersion: Int,
        in database: Database,
        into result: inout WorkspaceReadResult
    ) throws {
        let placeholders = Array(repeating: "?", count: sessionKeys.count).joined(separator: ", ")
        let sql = """
            SELECT sessionID, schemaVersion, fingerprintJSON, payloadBLOB
            FROM \(AnalysisSessionCacheSchema.workspaceCacheTableName)
            WHERE accountIdentifier = ? AND sessionID IN (\(placeholders))
            """
        let arguments = StatementArguments([accountIdentifier] + sessionKeys)
        let rows = try Row.fetchAll(database, sql: sql, arguments: arguments)

        for row in rows {
            let sessionKey: String = row["sessionID"]
            let rowSchemaVersion: Int = row["schemaVersion"]
            let fingerprintJSON: String = row["fingerprintJSON"]
            let payloadBLOB: Data = row["payloadBLOB"]
            guard rowSchemaVersion == expectedSchemaVersion,
                  !fingerprintJSON.isEmpty,
                  let uuid = UUID(uuidString: sessionKey),
                  let decompressed = try? AnalysisSessionCacheCodec.decompress(payloadBLOB)
            else {
                result.invalidKeys.append(sessionKey)
                continue
            }
            let sessionID = ConnectionSessionID(rawValue: uuid)
            result.payloads[sessionID] = AnalysisWorkspaceCachePayload(
                sessionID: sessionID,
                fingerprintJSON: fingerprintJSON,
                payloadData: decompressed
            )
            result.validKeys.append(sessionKey)
        }
    }

    /// 読取後に破損行の削除および有効行の最終アクセス時刻更新を実行します。
    ///
    /// 責務: GRDB `read` 完了後の独立した `write` で2段階削除・アクセス時刻更新を行い、失敗時はフォールバック継続します。
    private static func applyWorkspaceReadSideEffects(
        invalidKeys: [String],
        validKeys: [String],
        accountIdentifier: String,
        databaseQueue: DatabaseQueue,
        now: @Sendable () -> Date
    ) async {
        if !invalidKeys.isEmpty {
            try? await databaseQueue.write { database in
                try deleteRows(
                    in: AnalysisSessionCacheSchema.workspaceCacheTableName,
                    sessionKeys: invalidKeys,
                    accountIdentifier: accountIdentifier,
                    database: database
                )
            }
        }
        guard !validKeys.isEmpty,
              let timestamp = try? ConnectionSessionMicrosecondTimestamp.microseconds(for: now())
        else { return }
        try? await databaseQueue.write { database in
            for start in stride(from: 0, to: validKeys.count, by: sessionQueryChunkSize) {
                let chunk = Array(validKeys[start..<min(start + sessionQueryChunkSize, validKeys.count)])
                let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
                let sql = """
                    UPDATE \(AnalysisSessionCacheSchema.workspaceCacheTableName)
                    SET lastAccessedAtMicroseconds = ? WHERE accountIdentifier = ? AND sessionID IN (\(placeholders))
                    """
                let values: [any DatabaseValueConvertible] = [timestamp, accountIdentifier] + chunk
                try database.execute(sql: sql, arguments: StatementArguments(values))
            }
        }
    }

    /// 単一セッションキャッシュを件数・合計サイズ上限に基づいてLRU剪定します。
    ///
    /// 責務: アクセス時刻降順で行を走査し、件数上限または合計バイト数上限を超えた古い行を削除します。
    private static func pruneSingleSessionCaches(
        accountIdentifier: String, maxCount: Int, maxTotalBytes: Int, in database: Database
    ) throws {
        let rows = try Row.fetchAll(
            database,
            sql: """
                SELECT sessionID, byteSize FROM \(AnalysisSessionCacheSchema.singleSessionCacheTableName)
                WHERE accountIdentifier = ? ORDER BY lastAccessedAtMicroseconds DESC, sessionID ASC
                """,
            arguments: [accountIdentifier]
        )
        let candidates = rows.map { SingleSessionPruneCandidate(sessionKey: $0["sessionID"], byteSize: $0["byteSize"]) }
        var keptCount = 0
        var keptBytes = 0
        var keysToDelete: [String] = []
        for candidate in candidates {
            if keptCount < maxCount && keptBytes + candidate.byteSize <= maxTotalBytes {
                keptCount += 1
                keptBytes += candidate.byteSize
            } else {
                keysToDelete.append(candidate.sessionKey)
            }
        }
        if !keysToDelete.isEmpty {
            try deleteRows(
                in: AnalysisSessionCacheSchema.singleSessionCacheTableName,
                sessionKeys: keysToDelete, accountIdentifier: accountIdentifier, database: database
            )
        }
    }

    /// 親接続セッションの存在と所有アカウント一致を検証します。
    ///
    /// 責務: 存在しないセッションや別アカウント所有セッションへのキャッシュ上書き・誤紐付けを拒否します。
    private static func verifyParentSession(sessionKey: String, accountIdentifier: String, in database: Database) throws {
        guard let storedAccount = try String.fetchOne(
            database,
            sql: "SELECT accountIdentifier FROM connection_sessions WHERE id = ?",
            arguments: [sessionKey]
        ) else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        guard storedAccount == accountIdentifier else {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
    }

    /// 指定テーブルからセッションID群に一致する行をチャンク分割で削除します。
    ///
    /// 責務: `accountIdentifier` 一致を必須条件とし、バインド変数上限を超えない単位で安全に行を削除します。
    private static func deleteRows(
        in tableName: String, sessionKeys: [String], accountIdentifier: String, database: Database
    ) throws {
        for start in stride(from: 0, to: sessionKeys.count, by: sessionQueryChunkSize) {
            let chunk = Array(sessionKeys[start..<min(start + sessionQueryChunkSize, sessionKeys.count)])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
            let sql = "DELETE FROM \(tableName) WHERE accountIdentifier = ? AND sessionID IN (\(placeholders))"
            let arguments = StatementArguments([accountIdentifier] + chunk)
            try database.execute(sql: sql, arguments: arguments)
        }
    }

    /// セッション識別子群を重複なし・小文字UUID文字列へ正規化します。
    ///
    /// 責務: DB 主キー規約に合わせて全セッションIDを小文字正規化し、決定論的順序で重複排除します。
    private static func normalizedUniqueKeys(for sessionIDs: [ConnectionSessionID]) -> [String] {
        Array(Set(sessionIDs.map { $0.rawValue.uuidString.lowercased() })).sorted()
    }

    /// 呼び出し元アクターを切り離したバックグラウンドタスクで処理を実行しキャンセルを伝播します。
    ///
    /// 責務: `@MainActor` からの呼び出し時でも圧縮・JSON・SQLite 処理をメインスレッドから分離します。
    private func runDetached<Value: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let task = Task.detached(priority: .userInitiated) {
            try await operation()
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }
}
