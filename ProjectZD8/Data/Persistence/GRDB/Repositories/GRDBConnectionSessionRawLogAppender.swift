import Foundation
import GRDB
import ZD8Domain

/// 既存Raw表への採番追記と親session集計更新を同じGRDB境界で実行します。
struct GRDBConnectionSessionRawLogAppender {
    /// 未デコード応答を次のRaw sequenceへ採番して追加します。
    ///
    /// 責務: 1件の未デコード応答をopen sessionへ採番追記して親集計を同期します。
    /// 本番の記録はチャンク保存(`insertNumbered`)を使い、これを使うのは取得証跡のbatch API(`saveRespondedRequest`)だけです。
    /// - Parameters:
    ///   - observation: 追加する未デコード応答。
    ///   - sessionID: Rawと集計を所有する接続session。
    ///   - database: 呼出元が所有するGRDB transaction境界。
    /// - Returns: 採番済みsequenceを持つcanonical Raw entry。
    /// - Throws: session不在、終了済み、整数範囲外、またはSQLite保存失敗。
    func appendNextSequence(
        _ observation: OBDRawResponseObservation,
        to sessionID: ConnectionSessionID,
        in database: Database
    ) throws -> ConnectionSessionRawLogEntry {
        guard let session = try fetchSession(sessionID, database: database), session.endedAt == nil,
              let elapsed = Int64(exactly: observation.batchElapsedNanoseconds) else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        let sessionKey = sessionID.rawValue.uuidString.lowercased()
        guard let sequence = try Int64.fetchOne(
            database,
            sql: "SELECT COALESCE(MAX(sequence), -1) + 1 FROM connection_session_raw_logs WHERE sessionID = ?",
            arguments: [sessionKey]
        ) else {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
        let entry = ConnectionSessionRawLogEntry(
            sequence: sequence,
            observedAt: observation.observedAt,
            batchElapsedNanoseconds: UInt64(elapsed),
            service: observation.request.service,
            pid: observation.request.pid,
            header: observation.request.header,
            payload: observation.payload
        )
        try insertNumbered([entry], into: session, in: database)
        return entry
    }

    /// 呼出元が採番済みのRaw entry群を追加し親集計を1回で更新します。
    ///
    /// 責務: 検証済みopen sessionへRaw行を順にinsertし、件数・バイト数・転送状態を同期します。
    /// - Parameters:
    ///   - entries: 採番済みsequenceを持つ追加対象。空なら何も書きません。
    ///   - session: 呼出元が同じtransactionで読み取った未終了session。
    ///   - database: 呼出元が所有するGRDB transaction境界。
    /// - Throws: 主キー重複などのSQLite制約違反、または保存失敗。
    func insertNumbered(
        _ entries: [ConnectionSessionRawLogEntry],
        into session: ConnectionSession,
        in database: Database
    ) throws {
        guard !entries.isEmpty else { return }
        let key = session.id.rawValue.uuidString.lowercased()
        let pendingPublish = try Bool.fetchOne(
            database,
            sql: "SELECT metadataPendingPublish FROM connection_sessions WHERE id = ?",
            arguments: [key]
        ) ?? false
        var session = session
        for entry in entries {
            try ConnectionSessionRawLogRecord(entry: entry, sessionID: session.id).insert(database)
        }
        session.rawLogSummary.recordCount += Int64(entries.count)
        session.rawLogSummary.byteCount += entries.reduce(Int64(0)) { $0 + Int64($1.payload.count) }
        session.rawLogSummary.localState = .available
        session.rawLogSummary.cloudState = .pending
        session.rawLogSummary.manifestDigest = nil
        session.rawLogSummary.macImportReceipt = nil
        session.rawLogSummary.lastAccessedAt = nil
        if entries.requiresExtendedPIDFormat {
            session.requiresExtendedPIDFormat = true
        }
        try ConnectionSessionRecord(
            session: session,
            metadataPendingPublish: pendingPublish
        ).update(database)
    }

    /// 終了確定時の接続セッションへDB上の集計・拡張PID要否・未公開フラグを引き継いだレコードを生成します。
    ///
    /// 責務: アプリ保持セッションへ永続化済みのRaw要約・KPI・負荷要約・拡張PID要否・再公開待ちフラグを統合し、
    /// 子Rawログの実レコード有無から `requiresExtendedPIDFormat` を決定論的に確定します。
    /// - Parameters:
    ///   - session: アプリケーション層から渡された終了対象セッション。
    ///   - stored: 同一トランザクションで取得した既存の永続レコード。
    ///   - storedDomain: `stored` を変換した既存のDomainセッション。
    ///   - endedAt: 保存する終了日時。
    ///   - reason: 保存する終了理由。
    ///   - database: 現在のGRDB境界。
    /// - Returns: 保存・照合に使用する `ConnectionSessionRecord`。
    /// - Throws: 子Rawログの存在照会に失敗した場合のGRDBエラー。
    nonisolated static func finishedSessionRecord(
        from session: ConnectionSession,
        stored: ConnectionSessionRecord,
        storedDomain: ConnectionSession,
        endedAt: Date,
        reason: ConnectionSessionEndReason,
        database: Database
    ) throws -> ConnectionSessionRecord {
        var ended = session
        ended.rawLogSummary = storedDomain.rawLogSummary
        ended.drivingKPI = storedDomain.drivingKPI
        if ended.acquisitionLoadSummary == nil {
            ended.acquisitionLoadSummary = storedDomain.acquisitionLoadSummary
        }
        let hasExtendedRawLogs = try hasExtendedPIDRawLogs(sessionID: stored.id, database: database)
        ended.requiresExtendedPIDFormat = session.requiresExtendedPIDFormat
            || storedDomain.requiresExtendedPIDFormat
            || hasExtendedRawLogs
        ended.endedAt = endedAt
        ended.endReason = reason
        return ConnectionSessionRecord(
            session: ended,
            metadataPendingPublish: stored.metadataPendingPublish
        )
    }

    /// 指定セッションの子Rawログに拡張PID転送形式v3が必要な行が存在するかを判定します。
    ///
    /// 責務: `connection_session_raw_logs` テーブルから `pid > 255`・`header IS NOT NULL`・`service = 34` の存在を決定論的に返します。
    /// - Parameters:
    ///   - sessionID: 小文字UUID形式の接続セッションキー。
    ///   - database: 現在のGRDB境界。
    /// - Returns: 拡張PID形式が必要なRawログが1件以上存在する場合は `true`。
    /// - Throws: SQLite照会に失敗した場合のGRDBエラー。
    nonisolated static func hasExtendedPIDRawLogs(
        sessionID: String,
        database: Database
    ) throws -> Bool {
        let count = try Int.fetchOne(
            database,
            sql: """
                SELECT EXISTS(
                    SELECT 1 FROM connection_session_raw_logs
                    WHERE sessionID = ? AND (pid > 255 OR header IS NOT NULL OR service = 34)
                )
                """,
            arguments: [sessionID]
        ) ?? 0
        return count != 0
    }

    /// SQLiteから親接続sessionを復元します。
    ///
    /// 責務: 1件のsession keyを検証済みDomain sessionへ変換します。
    /// - Parameters:
    ///   - sessionID: 復元する接続session識別子。
    ///   - database: 現在のGRDB境界。
    /// - Returns: 保存済みsession、または不在時の `nil`。
    /// - Throws: 保存値がDomainへ復元できない場合は整合性エラー。
    func fetchSession(
        _ sessionID: ConnectionSessionID,
        database: Database
    ) throws -> ConnectionSession? {
        let key = sessionID.rawValue.uuidString.lowercased()
        guard let record = try ConnectionSessionRecord.fetchOne(database, key: key) else { return nil }
        guard let session = record.makeDomainSession() else {
            throw ConnectionSessionRepositoryError.integrityConflict
        }
        return session
    }
}
