import Foundation
import GRDB
import ZD8Domain

/// GRDB/SQLite へ走行環境スナップショットおよび地点サンプルを保存・検索・削除します。
nonisolated final class GRDBDrivingEnvironmentSnapshotRepository: DrivingEnvironmentSnapshotRepository {
    /// SQLite の直列化された読書き境界です。
    private let databaseQueue: DatabaseQueue

    /// SQLite バインド変数上限を考慮した 1 クエリあたりのセッション ID チャンク上限です。
    private static let sessionQueryChunkSize = 400

    /// 取得待ちセッションを列挙する SQL です。
    private static let pendingFetchSQL = """
        SELECT s.id
        FROM connection_sessions s
        WHERE s.accountIdentifier = ?
          AND s.endedAt IS NOT NULL
          AND EXISTS (
              SELECT 1
              FROM connection_session_location_samples ls
              WHERE ls.sessionID = s.id
          )
          AND NOT EXISTS (
              SELECT 1
              FROM driving_environment_snapshots des
              WHERE des.sessionID = s.id
          )
        ORDER BY s.endedAt DESC, s.id ASC
        """

    /// リモートアップロード保留中のセッションを列挙する SQL です。
    private static let pendingRemoteUploadSQL = """
        SELECT sessionID
        FROM driving_environment_snapshots
        WHERE accountIdentifier = ?
          AND pendingRemoteUpload = 1
        ORDER BY fetchedAtMicroseconds DESC, sessionID ASC
        """

    /// 環境スナップショット未保存の終了済みセッションを列挙する SQL です。
    private static let endedSessionIDsWithoutSnapshotSQL = """
        SELECT s.id
        FROM connection_sessions s
        WHERE s.accountIdentifier = ?
          AND s.endedAt IS NOT NULL
          AND NOT EXISTS (
              SELECT 1
              FROM driving_environment_snapshots des
              WHERE des.sessionID = s.id
                AND des.accountIdentifier = s.accountIdentifier
          )
        ORDER BY s.endedAt DESC, s.id ASC
        """

    /// 指定 DB Queue へ Migration を適用して生成します。
    ///
    /// 責務: 1 件の SQLite 接続を走行環境スキーマ利用可能状態へ移行します。
    /// - Parameter databaseQueue: 環境スナップショットを保存する DB Queue。
    /// - Throws: Migration を完了できない場合の GRDB エラー。
    init(databaseQueue: DatabaseQueue) throws {
        self.databaseQueue = databaseQueue
        try ProjectZD8DatabaseMigrator.migrator.migrate(databaseQueue)
    }

    /// 指定したセッション・アカウントの環境スナップショットを返します。
    ///
    /// 責務: 1 回の読取トランザクションでアカウント境界を検証しながら親スナップショットと連番順サンプルを復元します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 保存済みスナップショット。未保存またはアカウント不一致時は `nil`。
    /// - Throws: 復元不能は `.integrityConflict`、それ以外の読取失敗は `.persistenceUnavailable`。
    func snapshot(for sessionID: ConnectionSessionID, accountIdentifier: String) throws -> DrivingEnvironmentSnapshot? {
        try translatingErrors {
            let sessionKey = sessionID.rawValue.uuidString.lowercased()
            return try databaseQueue.read { database in
                guard let snapshotRecord = try DrivingEnvironmentSnapshotRecord
                    .filter(Column("sessionID") == sessionKey && Column("accountIdentifier") == accountIdentifier)
                    .fetchOne(database)
                else {
                    return nil
                }
                let samples = try DrivingEnvironmentSampleRecord
                    .filter(Column("sessionID") == sessionKey)
                    .order(Column("sequence"))
                    .fetchAll(database)
                    .map { try $0.makeDomainSample() }
                return try snapshotRecord.makeDomainSnapshot(samples: samples)
            }
        }
    }

    /// 複数セッション・アカウントの環境スナップショットをチャンク一括読込で返します。
    ///
    /// 責務: `SQLITE_MAX_VARIABLE_NUMBER` を考慮した 400 件単位チャンクの `IN (...)` クエリで N+1 を解消して復元します。
    /// - Parameters:
    ///   - sessionIDs: 取得対象の接続セッション識別子配列。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: セッション識別子をキーとしたスナップショット辞書。
    /// - Throws: 復元不能は `.integrityConflict`、それ以外の読取失敗は `.persistenceUnavailable`。
    nonisolated func snapshots(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String
    ) throws -> [ConnectionSessionID: DrivingEnvironmentSnapshot] {
        let uniqueKeys = Array(Set(sessionIDs.map { $0.rawValue.uuidString.lowercased() })).sorted()
        guard !uniqueKeys.isEmpty else { return [:] }
        return try translatingErrors {
            try databaseQueue.read { database in
                var result: [ConnectionSessionID: DrivingEnvironmentSnapshot] = [:]
                for startIndex in stride(from: 0, to: uniqueKeys.count, by: Self.sessionQueryChunkSize) {
                    let endIndex = min(startIndex + Self.sessionQueryChunkSize, uniqueKeys.count)
                    let chunk = Array(uniqueKeys[startIndex..<endIndex])
                    let chunkSnapshots = try fetchSnapshotChunk(
                        sessionKeys: chunk,
                        accountIdentifier: accountIdentifier,
                        in: database
                    )
                    for (sessionID, snapshot) in chunkSnapshots {
                        result[sessionID] = snapshot
                    }
                }
                return result
            }
        }
    }

    /// チャンク単位のセッション識別子群からスナップショット辞書を復元します。
    ///
    /// 責務: 親スナップショット群と対応サンプル群を各 1 クエリで取得し、連番順を保って Domain 集約へ組み立てます。
    private nonisolated func fetchSnapshotChunk(
        sessionKeys: [String],
        accountIdentifier: String,
        in database: Database
    ) throws -> [ConnectionSessionID: DrivingEnvironmentSnapshot] {
        let snapshotRecords = try DrivingEnvironmentSnapshotRecord
            .filter(Column("accountIdentifier") == accountIdentifier && sessionKeys.contains(Column("sessionID")))
            .fetchAll(database)
        guard !snapshotRecords.isEmpty else { return [:] }
        let matchedKeys = snapshotRecords.map(\.sessionID)
        let sampleRecords = try DrivingEnvironmentSampleRecord
            .filter(matchedKeys.contains(Column("sessionID")))
            .order(Column("sessionID").asc, Column("sequence").asc)
            .fetchAll(database)
        let samplesByKey = Dictionary(grouping: sampleRecords, by: \.sessionID)
        var result: [ConnectionSessionID: DrivingEnvironmentSnapshot] = [:]
        for record in snapshotRecords {
            let domainSamples = try (samplesByKey[record.sessionID] ?? []).map { try $0.makeDomainSample() }
            let snapshot = try record.makeDomainSnapshot(samples: domainSamples)
            result[snapshot.sessionID] = snapshot
        }
        return result
    }

    /// 環境スナップショットを保存します。
    ///
    /// 責務: 1 つの書込みトランザクション内で親セッションの存在とアカウント一致を検証し、スナップショットとサンプルを原子的に保存します。
    /// - Parameters:
    ///   - snapshot: 保存する環境スナップショット。
    ///   - isPendingRemoteUpload: CloudKit へのアップロード待ち状態にする場合は `true`。
    /// - Throws: 親セッション不在は `.invalidSession`、アカウント不一致や制約違反は `.integrityConflict`、それ以外は `.persistenceUnavailable`。
    func save(_ snapshot: DrivingEnvironmentSnapshot, isPendingRemoteUpload: Bool) throws {
        try translatingErrors {
            let sessionKey = snapshot.sessionID.rawValue.uuidString.lowercased()
            let snapshotRecord = try DrivingEnvironmentSnapshotRecord(
                snapshot: snapshot,
                isPendingRemoteUpload: isPendingRemoteUpload
            )
            let sampleRecords = try snapshot.samples.map {
                try DrivingEnvironmentSampleRecord(sample: $0, sessionID: snapshot.sessionID)
            }
            try databaseQueue.write { database in
                try verifyParentSession(
                    sessionKey: sessionKey,
                    accountIdentifier: snapshot.accountIdentifier,
                    in: database
                )
                try snapshotRecord.save(database)
                try DrivingEnvironmentSampleRecord
                    .filter(Column("sessionID") == sessionKey)
                    .deleteAll(database)
                for sampleRecord in sampleRecords {
                    try sampleRecord.insert(database)
                }
            }
        }
    }

    /// 指定したセッション・アカウントの環境スナップショットを削除します。
    ///
    /// 責務: 所有アカウントが一致するスナップショットを削除し、`ON DELETE CASCADE` で配下サンプルも消去します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Throws: 削除失敗時は `.persistenceUnavailable`。
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) throws {
        try translatingErrors {
            let sessionKey = sessionID.rawValue.uuidString.lowercased()
            try databaseQueue.write { database in
                _ = try DrivingEnvironmentSnapshotRecord
                    .filter(Column("sessionID") == sessionKey && Column("accountIdentifier") == accountIdentifier)
                    .deleteAll(database)
            }
        }
    }

    /// 指定したアカウントに紐づく全環境スナップショットを削除します。
    ///
    /// 責務: アカウント配下の全スナップショットを削除し、`ON DELETE CASCADE` で配下サンプルも消去します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    /// - Throws: 削除失敗時は `.persistenceUnavailable`。
    func deleteAll(for accountIdentifier: String) throws {
        try translatingErrors {
            try databaseQueue.write { database in
                _ = try DrivingEnvironmentSnapshotRecord
                    .filter(Column("accountIdentifier") == accountIdentifier)
                    .deleteAll(database)
            }
        }
    }

    /// 環境データ取得待ちのセッション識別子一覧を返します。
    ///
    /// 責務: 終了済み・位置サンプル 1 件以上・環境スナップショット未登録のセッションを終了時刻の新しい順で列挙します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    /// - Returns: 取得待ちのセッション識別子配列。
    /// - Throws: 不正な UUID 文字列は `.integrityConflict`、読取失敗は `.persistenceUnavailable`。
    func pendingFetchSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        try fetchSessionIDs(sql: Self.pendingFetchSQL, accountIdentifier: accountIdentifier)
    }

    /// リモートアップロード保留中のセッション識別子一覧を返します。
    ///
    /// 責務: `pendingRemoteUpload == 1` のスナップショットが持つセッション識別子を列挙します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    /// - Returns: アップロード待ちのセッション識別子配列。
    /// - Throws: 不正な UUID 文字列は `.integrityConflict`、読取失敗は `.persistenceUnavailable`。
    func pendingRemoteUploadSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        try fetchSessionIDs(sql: Self.pendingRemoteUploadSQL, accountIdentifier: accountIdentifier)
    }

    /// 指定したセッションをリモートアップロード済みとして記録します。
    ///
    /// 責務: 対象アカウントに属するスナップショットの `pendingRemoteUpload` を `0` へ更新します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Throws: 対象不在またはアカウント不一致は `.invalidSession`、更新失敗は `.persistenceUnavailable`。
    func markRemoteUploaded(sessionID: ConnectionSessionID, accountIdentifier: String) throws {
        try translatingErrors {
            let sessionKey = sessionID.rawValue.uuidString.lowercased()
            try databaseQueue.write { database in
                try database.execute(
                    sql: """
                        UPDATE driving_environment_snapshots
                        SET pendingRemoteUpload = 0
                        WHERE sessionID = ? AND accountIdentifier = ?
                        """,
                    arguments: [sessionKey, accountIdentifier]
                )
                if database.changesCount == 0 {
                    throw DrivingEnvironmentError.invalidSession
                }
            }
        }
    }

    /// 環境スナップショットがローカル未保存の終了済みセッション識別子一覧を返します。
    ///
    /// 責務: 位置軌跡テーブルの有無を問わず、CloudKit 復元候補となる終了済みセッションを終了日時の降順で列挙します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    /// - Returns: 環境スナップショット未保存の終了済みセッション識別子配列。
    /// - Throws: 不正な UUID 文字列は `.integrityConflict`、読取失敗は `.persistenceUnavailable`。
    func endedSessionIDsWithoutSnapshot(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        try fetchSessionIDs(sql: Self.endedSessionIDsWithoutSnapshotSQL, accountIdentifier: accountIdentifier)
    }

    /// 親接続セッションの存在とアカウント一致を検証します。
    ///
    /// 責務: 別アカウントへの紐付けや存在しないセッションへの環境データ保存をトランザクション内で拒否します。
    /// - Parameters:
    ///   - sessionKey: 小文字 UUID 文字列のセッション識別子。
    ///   - accountIdentifier: 保存しようとしているアカウント識別子。
    ///   - database: 書込みトランザクション中の SQLite 接続。
    /// - Throws: セッション不在時は `.invalidSession`、アカウント不一致時は `.integrityConflict`。
    private func verifyParentSession(
        sessionKey: String,
        accountIdentifier: String,
        in database: Database
    ) throws {
        guard let storedAccount = try String.fetchOne(
            database,
            sql: "SELECT accountIdentifier FROM connection_sessions WHERE id = ?",
            arguments: [sessionKey]
        ) else {
            throw DrivingEnvironmentError.invalidSession
        }
        guard storedAccount == accountIdentifier else {
            throw DrivingEnvironmentError.integrityConflict
        }
    }

    /// 指定 SQL からセッション識別子配列を取得します。
    ///
    /// 責務: 文字列 ID の一覧を読み取り、すべて有効な `ConnectionSessionID` へ変換して返します。
    /// - Parameters:
    ///   - sql: 単一の文字列セッション ID 列を返す SQL 文。
    ///   - accountIdentifier: 束縛するアカウント識別子。
    /// - Returns: 変換済みのセッション識別子配列。
    /// - Throws: 不正な UUID 文字列は `.integrityConflict`、読取失敗は `.persistenceUnavailable`。
    private func fetchSessionIDs(sql: String, accountIdentifier: String) throws -> [ConnectionSessionID] {
        try translatingErrors {
            let identifiers = try databaseQueue.read { database in
                try String.fetchAll(database, sql: sql, arguments: [accountIdentifier])
            }
            return try identifiers.map { identifier in
                guard let uuid = UUID(uuidString: identifier) else {
                    throw DrivingEnvironmentError.integrityConflict
                }
                return ConnectionSessionID(rawValue: uuid)
            }
        }
    }

    /// 処理の失敗を `DrivingEnvironmentError` へ変換します。
    ///
    /// 責務: 既に分類済みのドメインエラーはそのまま保持し、SQLite 制約違反は `.integrityConflict`、
    /// その他のエラーは `.persistenceUnavailable` へ変換します。
    /// - Parameter body: 実行する処理。
    /// - Returns: 処理の戻り値。
    /// - Throws: `DrivingEnvironmentError`。
    private func translatingErrors<Value>(_ body: () throws -> Value) throws -> Value {
        do {
            return try body()
        } catch let error as DrivingEnvironmentError {
            throw error
        } catch let error as DatabaseError where error.resultCode == .SQLITE_CONSTRAINT {
            throw DrivingEnvironmentError.integrityConflict
        } catch {
            throw DrivingEnvironmentError.persistenceUnavailable
        }
    }
}
