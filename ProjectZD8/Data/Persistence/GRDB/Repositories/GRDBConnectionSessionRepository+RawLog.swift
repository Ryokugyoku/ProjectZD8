import Foundation
import GRDB
import ZD8Domain

extension GRDBConnectionSessionRepository {
    /// セッション内のRaw応答を記録順で復元します。
    ///
    /// 責務: 1件のセッションに属するGRDB Rawログを順序付きDomain値へ変換します。
    /// - Parameter sessionID: 読み込む接続セッションID。
    /// - Returns: `sequence`昇順の未デコードRawログ。
    /// - Throws: SQLite読込または保存値検証に失敗した場合のエラー。
    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] {
        try databaseQueue.read { database in
            let records = try rawLogRecords(for: sessionID, database: database)
            return try records.map { record in
                guard let entry = record.makeDomainEntry() else {
                    throw ConnectionSessionRepositoryError.integrityConflict
                }
                return entry
            }
        }
    }

    /// 指定セッションのRawログ件数をSQLite集計で返します。
    ///
    /// 責務: 1件のセッションIDを子Rawログ行の総件数へ変換します。
    /// - Parameter sessionID: 件数を取得する接続セッションID。
    /// - Returns: 保存済みRawログ行数。
    /// - Throws: SQLite集計読込に失敗した場合のエラー。
    func entryCount(for sessionID: ConnectionSessionID) throws -> Int {
        try databaseQueue.read { database in
            try ConnectionSessionRawLogRecord
                .filter(Column("sessionID") == sessionID.rawValue.uuidString.lowercased())
                .fetchCount(database)
        }
    }

    /// 指定セッションのRawログを記録順カーソルで分割して返します。
    ///
    /// 責務: 1件のセッションIDと記録順カーソルを上限付きの次ページへ変換します。
    /// - Parameters:
    ///   - sessionID: 読み込む接続セッションID。
    ///   - sequence: 直前に読み込んだ記録順序。先頭ページでは `nil`。
    ///   - limit: 1回で返す最大件数。
    /// - Returns: `sequence`昇順の次ページRawログ。
    /// - Throws: SQLite読込または保存値検証に失敗した場合のエラー。
    func entries(
        for sessionID: ConnectionSessionID,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry] {
        try databaseQueue.read { database in
            var request = ConnectionSessionRawLogRecord
                .filter(Column("sessionID") == sessionID.rawValue.uuidString.lowercased())
            if let sequence {
                request = request.filter(Column("sequence") > sequence)
            }
            let records = try request
                .order(Column("sequence"))
                .limit(max(0, limit))
                .fetchAll(database)
            return try decodeRawLogEntries(records)
        }
    }

    /// 指定セッションの指定PID集合に一致するRawログを記録順カーソルで分割して返します。
    ///
    /// 責務: SQLiteクエリ上で対象Service/PIDと記録順カーソルを絞り込み、不要なBLOB読出しを避けて次ページを返します。
    /// - Parameters:
    ///   - sessionID: 読み込む接続セッションID。
    ///   - requests: 抽出対象のOBD Service/PID集合。
    ///   - sequence: 直前に読み込んだ記録順序。先頭ページでは `nil`。
    ///   - limit: 1回で返す最大件数。
    /// - Returns: `sequence`昇順で指定PIDに一致する上限以下のRawログ。
    /// - Throws: SQLite読込または保存値検証に失敗した場合のエラー。
    func entries(
        for sessionID: ConnectionSessionID,
        matching requests: Set<OBDPIDRequest>,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry] {
        guard !requests.isEmpty, limit > 0 else { return [] }
        return try databaseQueue.read { database in
            let pidPredicates = requests
                .sorted { ($0.service, $0.pid, $0.header ?? 0) < ($1.service, $1.pid, $1.header ?? 0) }
                .map { req in
                    let headerPredicate = req.header.map { Column("header") == Int($0) } ?? (Column("header") == nil)
                    return Column("service") == Int(req.service)
                        && Column("pid") == Int(req.pid)
                        && headerPredicate
                }
            var request = ConnectionSessionRawLogRecord
                .filter(Column("sessionID") == sessionID.rawValue.uuidString.lowercased())
            if let first = pidPredicates.first {
                let combined = pidPredicates.dropFirst().reduce(first) { $0 || $1 }
                request = request.filter(combined)
            }
            if let sequence {
                request = request.filter(Column("sequence") > sequence)
            }
            let records = try request
                .order(Column("sequence"))
                .limit(limit)
                .fetchAll(database)
            return try decodeRawLogEntries(records)
        }
    }

    /// 指定車両に属する全セッションのRaw応答を時系列で復元します。
    ///
    /// 責務: 1件のアカウントと車両IDを学習抽出可能なセッション境界付きRawログへ変換します。
    /// - Parameters:
    ///   - vehicleID: 抽出対象の登録車両ID。
    ///   - accountIdentifier: 車両とセッションを所有するAppleアカウント識別子。
    /// - Returns: セッション開始日時、セッションID、`sequence` の安定順で並ぶRawログ。
    /// - Throws: SQLite読込または保存値検証に失敗した場合のエラー。
    func entries(
        for vehicleID: VehicleID,
        accountIdentifier: String
    ) throws -> [VehicleConnectionSessionRawLogEntry] {
        try databaseQueue.read { database in
            let records = try ConnectionSessionRecord
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("vehicleID") == vehicleID.rawValue.uuidString.lowercased())
                .order(Column("startedAt"), Column("id"))
                .fetchAll(database)
            return try records.flatMap { record in
                guard let session = record.makeDomainSession(), session.vehicle?.id == vehicleID else {
                    throw ConnectionSessionRepositoryError.integrityConflict
                }
                return try rawLogRecords(for: session.id, database: database).map { rawRecord in
                    guard let entry = rawRecord.makeDomainEntry() else {
                        throw ConnectionSessionRepositoryError.integrityConflict
                    }
                    return VehicleConnectionSessionRawLogEntry(
                        vehicleID: vehicleID,
                        sessionID: session.id,
                        sessionStartedAt: session.startedAt,
                        entry: entry
                    )
                }
            }
        }
    }

    /// CloudKit保存済みManifestをセッションへ記録します。
    ///
    /// 責務: 1件の終了済みセッションを指定DigestのCloudKit保存済み状態へ遷移させます。
    /// - Parameters:
    ///   - sessionID: 更新する接続セッションID。
    ///   - manifestDigest: 保存済みAssetバイトのSHA-256。
    /// - Throws: セッション状態不正またはSQLite更新失敗。
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {
        try databaseQueue.write { database in
            guard let existing = try fetchSessionWithRecord(sessionID, database: database),
                  existing.session.endedAt != nil,
                  !manifestDigest.isEmpty else {
                throw ConnectionSessionRepositoryError.invalidState
            }
            var session = existing.session
            if session.rawLogSummary.localState != .removed,
               try GRDBConnectionSessionRawLogAppender.hasExtendedPIDRawLogs(
                   sessionID: existing.record.id,
                   database: database
               ) {
                session.requiresExtendedPIDFormat = true
            }
            session.rawLogSummary.cloudState = .uploaded
            session.rawLogSummary.manifestDigest = manifestDigest
            session.rawLogSummary.macImportReceipt = nil
            try ConnectionSessionRecord(
                session: session,
                metadataPendingPublish: existing.record.metadataPendingPublish
            ).update(database)
        }
    }

    /// CloudKit転送失敗を再試行可能状態として記録します。
    ///
    /// 責務: 1件のRawログ保有セッションをCloudKit転送失敗状態へ遷移させます。
    /// - Parameter sessionID: 更新する接続セッションID。
    /// - Throws: セッション状態不正またはSQLite更新失敗。
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {
        try updateSession(sessionID) { session in
            guard session.rawLogSummary.localState == .available else {
                throw ConnectionSessionRepositoryError.invalidState
            }
            session.rawLogSummary.cloudState = .failed
        }
    }

    /// Mac取込受領証をセッションへ保存します。
    ///
    /// 責務: 1件のMac受領証を同じDigestのセッションManifestへ関連付けます。
    /// - Parameters:
    ///   - receipt: Macが発行した永続取込受領証。
    ///   - sessionID: 更新する接続セッションID。
    /// - Throws: Manifest不一致またはSQLite更新失敗。
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {
        try updateSession(sessionID) { session in
            guard session.rawLogSummary.manifestDigest == receipt.manifestDigest else {
                throw ConnectionSessionRepositoryError.integrityConflict
            }
            session.rawLogSummary.macImportReceipt = receipt
        }
    }

    /// Rawログの最終閲覧日時を現在端末へ保存します。
    ///
    /// 責務: 1件のローカルRawキャッシュを指定閲覧日時へ更新します。
    /// - Parameters:
    ///   - date: Rawログを閲覧可能状態へした日時。
    ///   - sessionID: 更新するセッションID。
    /// - Throws: Raw不在、セッション不在、またはSQLite更新失敗。
    func markRawLogAccessed(at date: Date, sessionID: ConnectionSessionID) throws {
        try updateSession(sessionID) { session in
            guard session.rawLogSummary.localState != .removed else {
                throw ConnectionSessionRepositoryError.invalidState
            }
            session.rawLogSummary.lastAccessedAt = date
        }
    }

    /// セッション概要を残して現在端末のRawログだけを除去します。
    ///
    /// 責務: 取得batch・Rawログ削除と `.removed` 遷移を単一トランザクションで原子的に実行します。
    /// - Parameter sessionID: RawログPayloadを除去する接続セッションID。
    /// - Throws: 取得中、Rawログ不在、またはSQLite更新失敗。
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {
        try databaseQueue.write { database in
            guard let existing = try fetchSessionWithRecord(sessionID, database: database),
                  existing.session.endedAt != nil,
                  existing.session.rawLogSummary.localState == .available else {
                throw ConnectionSessionRepositoryError.invalidState
            }
            let key = sessionID.rawValue.uuidString.lowercased()
            let hasExtendedRawLogs = try GRDBConnectionSessionRawLogAppender.hasExtendedPIDRawLogs(
                sessionID: key,
                database: database
            )
            try database.execute(
                sql: "DELETE FROM connection_session_acquisition_batches WHERE sessionID = ?",
                arguments: [key]
            )
            try ConnectionSessionRawLogRecord
                .filter(Column("sessionID") == key)
                .deleteAll(database)
            var updated = existing.session
            if hasExtendedRawLogs {
                updated.requiresExtendedPIDFormat = true
            }
            updated.rawLogSummary.localState = .removed
            try ConnectionSessionRecord(
                session: updated,
                metadataPendingPublish: existing.record.metadataPendingPublish
            ).update(database)
        }
    }

    /// 後付け車両変更など、CloudKitへ再公開が必要なセッションID集合を返します。
    ///
    /// 責務: 指定アカウントで `metadataPendingPublish` が有効な全セッションIDを収集します。
    /// - Parameter accountIdentifier: 取得対象のAppleアカウント識別子。
    /// - Returns: 再公開待ちフラグが立っている接続セッションID集合。
    /// - Throws: SQLite読込または保存ID不正の場合のエラー。
    func pendingMetadataPublishSessionIDs(for accountIdentifier: String) throws -> Set<ConnectionSessionID> {
        try databaseQueue.read { database in
            let rawIDs = try ConnectionSessionRecord
                .select(Column("id"), as: String.self)
                .filter(Column("accountIdentifier") == accountIdentifier)
                .filter(Column("metadataPendingPublish") == true)
                .fetchAll(database)
            var result: Set<ConnectionSessionID> = []
            for rawID in rawIDs {
                guard let uuid = UUID(uuidString: rawID) else {
                    throw ConnectionSessionRepositoryError.integrityConflict
                }
                result.insert(ConnectionSessionID(rawValue: uuid))
            }
            return result
        }
    }

    /// 車両更新日時・停止確認結果・走行KPI算出日時が一致する場合のみ、メタデータ再公開待ちフラグを解除します。
    ///
    /// 責務: 公開開始時の `vehicleUpdatedAt`・`stopReviewDecision`・`drivingKPI?.computedAt` とDB上の現在値が
    /// すべて一致するときだけ `metadataPendingPublish` を解除します。
    /// - Parameters:
    ///   - sessionID: 解除対象の接続セッションID。
    ///   - expectedVehicleUpdatedAt: 公開処理開始時点で参照していた車両更新日時。
    ///   - expectedStopReviewDecision: 公開処理開始時点で参照していた停止確認結果。
    ///   - expectedDrivingKPIComputedAt: 公開処理開始時点で参照していた走行KPI算出日時。
    /// - Throws: SQLite書込みに失敗した場合のGRDBエラー。
    func clearMetadataPendingPublish(
        sessionID: ConnectionSessionID,
        expectedVehicleUpdatedAt: Date?,
        expectedStopReviewDecision: ConnectionSessionStopReviewDecision?,
        expectedDrivingKPIComputedAt: Date?
    ) throws {
        try databaseQueue.write { database in
            let key = sessionID.rawValue.uuidString.lowercased()
            guard let record = try ConnectionSessionRecord.fetchOne(database, key: key),
                  record.metadataPendingPublish,
                  GRDBConnectionSessionMetadataReconciler.optionalDatesMatchTransferPrecision(
                      record.vehicleUpdatedAt,
                      expectedVehicleUpdatedAt
                  ),
                  record.stopReviewDecision == expectedStopReviewDecision?.rawValue,
                  GRDBConnectionSessionMetadataReconciler.optionalDatesMatchTransferPrecision(
                      record.drivingKPIComputedAt,
                      expectedDrivingKPIComputedAt
                  ) else {
                return
            }
            try ConnectionSessionRecord
                .filter(Column("id") == key)
                .updateAll(database, Column("metadataPendingPublish").set(to: false))
        }
    }

    /// 複数セッションのローカルRaw表示集計を子テーブル実レコードから一括復元します。
    ///
    /// 責務: `localState != .removed` のセッション群を単一 `GROUP BY` クエリ（バインド上限対策のチャンク分割付き）で集計し、
    /// N+1 クエリを発生させずに件数・Payload合計・拡張PID要否を各セッションへ反映します。
    /// - Parameters:
    ///   - sessions: 補正対象の接続セッション配列。
    ///   - database: 現在のSQLiteアクセス境界。
    /// - Returns: 入力順を保ったまま実レコード集計を反映した接続セッション配列。
    /// - Throws: SQLite集計読込に失敗した場合のエラー。
    func sessionsWithActualLocalRawSummaries(
        _ sessions: [ConnectionSession],
        database: Database
    ) throws -> [ConnectionSession] {
        let targetKeys = sessions
            .filter { $0.rawLogSummary.localState != .removed }
            .map { $0.id.rawValue.uuidString.lowercased() }
        guard !targetKeys.isEmpty else { return sessions }
        let summaries = try fetchRawLogSummaryAggregates(for: targetKeys, database: database)
        return sessions.map { session in
            guard session.rawLogSummary.localState != .removed else { return session }
            let key = session.id.rawValue.uuidString.lowercased()
            let aggregate = summaries[key] ?? LocalRawSummaryAggregate(
                recordCount: 0,
                byteCount: 0,
                hasExtendedPID: false
            )
            var corrected = session
            corrected.rawLogSummary.recordCount = aggregate.recordCount
            corrected.rawLogSummary.byteCount = aggregate.byteCount
            if aggregate.recordCount > 0 {
                corrected.rawLogSummary.localState = .available
            }
            if aggregate.hasExtendedPID {
                corrected.requiresExtendedPIDFormat = true
            }
            return corrected
        }
    }

    /// 指定したセッションID群のRawログ集計をSQLiteバインド上限を考慮してチャンク取得します。
    ///
    /// 責務: `connection_session_raw_logs` を `GROUP BY sessionID` で一括集計し、セッションID辞書として返します。
    /// - Parameters:
    ///   - sessionKeys: 小文字UUID形式のセッションID配列。
    ///   - database: 現在のSQLiteアクセス境界。
    /// - Returns: セッションIDをキーにした集計結果辞書（Rawログ0件のセッションは含まれません）。
    /// - Throws: SQLite集計読込に失敗した場合のエラー。
    private func fetchRawLogSummaryAggregates(
        for sessionKeys: [String],
        database: Database
    ) throws -> [String: LocalRawSummaryAggregate] {
        let chunkSize = 500
        var result: [String: LocalRawSummaryAggregate] = [:]
        result.reserveCapacity(sessionKeys.count)
        var startIndex = 0
        while startIndex < sessionKeys.count {
            let endIndex = min(startIndex + chunkSize, sessionKeys.count)
            let chunk = Array(sessionKeys[startIndex..<endIndex])
            let placeholders = Array(repeating: "?", count: chunk.count).joined(separator: ", ")
            let sql = """
                SELECT sessionID,
                       COUNT(*) AS recordCount,
                       COALESCE(SUM(length(payload)), 0) AS byteCount,
                       COALESCE(MAX(CASE WHEN pid > 255 OR header IS NOT NULL OR service = 34 THEN 1 ELSE 0 END), 0) AS hasExtendedPID
                FROM connection_session_raw_logs
                WHERE sessionID IN (\(placeholders))
                GROUP BY sessionID
                """
            let rows = try Row.fetchAll(database, sql: sql, arguments: StatementArguments(chunk))
            for row in rows {
                let sessionID: String = row["sessionID"]
                let hasExtendedPID: Int64 = row["hasExtendedPID"] ?? 0
                result[sessionID] = LocalRawSummaryAggregate(
                    recordCount: row["recordCount"] ?? 0,
                    byteCount: row["byteCount"] ?? 0,
                    hasExtendedPID: hasExtendedPID != 0
                )
            }
            startIndex = endIndex
        }
        return result
    }

    /// 取得したRawログレコード配列をDomainエントリ配列へ検証付きで変換します。
    ///
    /// 責務: カーソル読取クエリ共通のレコード検証とDomain変換を担います。
    /// - Parameter records: 変換対象のGRDB Rawログレコード配列。
    /// - Returns: 検証済みのDomain Rawログ配列。
    /// - Throws: 範囲外の値を含むレコードが存在する場合は `ConnectionSessionRepositoryError.integrityConflict`。
    private func decodeRawLogEntries(_ records: [ConnectionSessionRawLogRecord]) throws -> [ConnectionSessionRawLogEntry] {
        try records.map { record in
            guard let entry = record.makeDomainEntry() else {
                throw ConnectionSessionRepositoryError.integrityConflict
            }
            return entry
        }
    }

    /// SQLiteから1件のセッションに属するRawログレコードを取得します。
    ///
    /// 責務: 1件の接続セッションIDを記録順のGRDB Rawログ配列へ変換します。
    /// - Parameters:
    ///   - sessionID: 取得する接続セッションID。
    ///   - database: 現在のSQLiteアクセス境界。
    /// - Returns: `sequence`昇順のGRDB Rawログレコード。
    /// - Throws: SQLite読込に失敗した場合のエラー。
    func rawLogRecords(
        for sessionID: ConnectionSessionID,
        database: Database
    ) throws -> [ConnectionSessionRawLogRecord] {
        try ConnectionSessionRawLogRecord
            .filter(Column("sessionID") == sessionID.rawValue.uuidString.lowercased())
            .order(Column("sequence"))
            .fetchAll(database)
    }
}

/// セッション単位のローカルRawログ一括集計結果です。
private struct LocalRawSummaryAggregate {
    /// 子Rawログのレコード件数です。
    let recordCount: Int64
    /// 子RawログPayloadの合計バイト数です。
    let byteCount: Int64
    /// 拡張PID形式（`pid > 255`・`header IS NOT NULL`・`service = 34`）が必要かを示します。
    let hasExtendedPID: Bool
}
