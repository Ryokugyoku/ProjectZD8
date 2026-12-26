import Foundation
import GRDB
import OSLog
import ZD8Domain

extension GRDBConnectionSessionAcquisitionRepository {
    /// 未登録sessionへmanifestと開始境界を1回だけ保存します。
    ///
    /// 責務: canonical manifest aggregateと開始境界を1回のSQLite transactionで保存し完全readback時だけ確定します。
    /// - Parameters:
    ///   - manifest: 全semantic fieldを持つ新規取得manifest。
    ///   - startedAt: 最初のRaw要求直前の開始境界時刻。
    ///   - sessionID: 親接続セッションID。
    /// - Throws: 重複、競合、または保存先失敗を区別する `ConnectionSessionAcquisitionRepositoryError`。
    func saveStartOnce(
        manifest: ConnectionSessionAcquisitionManifest,
        startedAt: Date,
        for sessionID: ConnectionSessionID
    ) throws {
        do {
            let expected = try canonicalStart(manifest: manifest, startedAt: startedAt)
            try measuredWrite(operation: .manifestPersistence) { database in
                if let stored = try readCanonicalStart(sessionID: sessionID, database: database) {
                    guard stored == expected else {
                        throw ConnectionSessionAcquisitionRepositoryError.conflict
                    }
                    throw ConnectionSessionAcquisitionRepositoryError.duplicate
                }
                let key = databaseKey(for: sessionID)
                guard try String.fetchOne(
                    database,
                    sql: "SELECT id FROM connection_sessions WHERE id = ?",
                    arguments: [key]
                ) != nil else {
                    throw ConnectionSessionAcquisitionRepositoryError.unavailable
                }
                try insertStart(expected, sessionID: key, database: database)
                guard try readCanonicalStart(sessionID: sessionID, database: database) == expected else {
                    throw ConnectionSessionAcquisitionRepositoryError.unavailable
                }
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("取得開始証拠保存失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// 開始済みsessionへ終了境界を1回だけ追記します。
    ///
    /// 責務: canonical終了境界を開始境界との時系列検証後に1回のSQLite transactionで追記します。
    /// - Parameters:
    ///   - endedAt: Raw取得終了境界時刻。
    ///   - reason: Raw取得停止の直接原因。
    ///   - sessionID: 親接続セッションID。
    /// - Throws: 重複、競合、開始欠落、時系列違反、または保存先失敗を区別するrepository error。
    func appendEnd(
        at endedAt: Date,
        reason: ConnectionSessionEndReason,
        for sessionID: ConnectionSessionID
    ) throws {
        do {
            let endedMicroseconds = try canonicalMicroseconds(for: endedAt)
            try measuredWrite(operation: .sessionTerminationPersistence) { database in
                try appendEndRecord(
                    sessionID: sessionID,
                    endedMicroseconds: endedMicroseconds,
                    reason: reason,
                    database: database
                )
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("取得終了境界保存失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// sessionのimmutable取得manifestを読み取ります。
    ///
    /// 責務: 正規化4表の完全なsealed aggregateをDomain manifestへ復元します。
    /// - Parameter sessionID: 読取対象の接続セッションID。
    /// - Returns: 保存済み取得manifest。
    /// - Throws: 未登録は `.notFound`、不完全または読取失敗は `.unavailable`。
    func manifest(for sessionID: ConnectionSessionID) throws -> ConnectionSessionAcquisitionManifest {
        do {
            return try databaseQueue.read { database in
                guard let canonical = try readCanonicalStart(sessionID: sessionID, database: database) else {
                    throw ConnectionSessionAcquisitionRepositoryError.notFound
                }
                return canonical.manifest
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("取得manifest読取失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// sessionのRaw取得境界を開始、終了順で読み取ります。
    ///
    /// 責務: 保存済みmicrosecond境界行を変更せずDomain event列へ復元します。
    /// - Parameter sessionID: 読取対象の接続セッションID。
    /// - Returns: 開始から終了の順に並ぶ境界event。
    /// - Throws: 保存値破損または読取失敗は `.unavailable`。
    func boundaryEvidence(for sessionID: ConnectionSessionID) throws -> [AcquisitionRawBoundaryEvidence] {
        do {
            return try databaseQueue.read { database in
                let records = try boundaryRecords(sessionID: sessionID, database: database)
                try validateBoundarySequence(records)
                return try records.map(makeBoundaryEvidence)
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("取得境界読取失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// sessionのRaw境界行を開始、終了順で取得します。
    ///
    /// 責務: 1件のsessionに属する境界recordを安定event順へ並べます。
    /// - Parameters:
    ///   - sessionID: 読取対象の接続セッションID。
    ///   - database: 現在のSQLite読取境界。
    /// - Returns: `started`、`ended` の順に並ぶrecord配列。
    /// - Throws: SQLite読取失敗時のGRDBエラー。
    func boundaryRecords(
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> [ConnectionSessionAcquisitionRawBoundaryRecord] {
        try ConnectionSessionAcquisitionRawBoundaryRecord.fetchAll(
            database,
            sql: """
                SELECT * FROM connection_session_acquisition_raw_boundaries
                WHERE sessionID = ?
                ORDER BY CASE eventKind WHEN 'started' THEN 0 ELSE 1 END
                """,
            arguments: [databaseKey(for: sessionID)]
        )
    }

    /// DBから読んだRaw境界列のappend-only時系列を検証します。
    ///
    /// 責務: 空列または正しいstarted、任意の後続endedだけを有効な保存状態として許可します。
    /// - Parameter records: event順へ整列済みのRaw境界record列。
    /// - Throws: event種別、reason、個数、時系列が不正な場合は `.unavailable`。
    func validateBoundarySequence(
        _ records: [ConnectionSessionAcquisitionRawBoundaryRecord]
    ) throws {
        guard !records.isEmpty else { return }
        guard records.count <= 2,
              records[0].eventKind == "started",
              records[0].endReason == nil else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        guard records.count == 2 else { return }
        guard records[1].eventKind == "ended",
              records[1].occurredAtMicroseconds >= records[0].occurredAtMicroseconds,
              let reason = records[1].endReason,
              ConnectionSessionEndReason(rawValue: reason) != nil else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// transaction内で終了境界レコードを検証・挿入・readbackします。
    ///
    /// 責務: 開始境界・既存終了境界・時系列を検証して終了境界を1回だけ永続化します。
    /// - Parameters:
    ///   - sessionID: 親接続セッションID。
    ///   - endedMicroseconds: canonical化された終了境界microsecond。
    ///   - reason: Raw取得停止の直接原因。
    ///   - database: 現在のSQLite書込境界。
    /// - Throws: 重複、競合、開始欠落、時系列違反、または保存先失敗。
    private func appendEndRecord(
        sessionID: ConnectionSessionID,
        endedMicroseconds: Int64,
        reason: ConnectionSessionEndReason,
        database: Database
    ) throws {
        let boundaries = try boundaryRecords(sessionID: sessionID, database: database)
        let started = try validatedSingleStartBoundary(in: boundaries)
        try rejectExistingEndBoundary(in: boundaries, endedMicroseconds: endedMicroseconds, reason: reason)
        guard endedMicroseconds >= started.occurredAtMicroseconds else {
            throw ConnectionSessionAcquisitionRepositoryError.endBeforeStart
        }
        let key = databaseKey(for: sessionID)
        let record = ConnectionSessionAcquisitionRawBoundaryRecord(
            sessionID: key,
            eventKind: "ended",
            occurredAtMicroseconds: endedMicroseconds,
            endReason: reason.rawValue
        )
        try record.insert(database)
        guard let readback = try ConnectionSessionAcquisitionRawBoundaryRecord.fetchOne(
            database,
            key: ["sessionID": key, "eventKind": "ended"]
        ), readback.occurredAtMicroseconds == endedMicroseconds,
              readback.endReason == reason.rawValue else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// 境界列に一意な開始境界が存在することを検証して返します。
    ///
    /// 責務: 開始欠落・重複・reason混入を明確なrepository errorへ分類します。
    /// - Parameter boundaries: sessionの境界レコード列。
    /// - Returns: 唯一の開始境界レコード。
    /// - Throws: 空列は `.startEvidenceMissing`、不整合は `.unavailable`。
    private func validatedSingleStartBoundary(
        in boundaries: [ConnectionSessionAcquisitionRawBoundaryRecord]
    ) throws -> ConnectionSessionAcquisitionRawBoundaryRecord {
        guard let started = boundaries.first(where: { $0.eventKind == "started" }) else {
            throw boundaries.isEmpty
                ? ConnectionSessionAcquisitionRepositoryError.startEvidenceMissing
                : ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        guard boundaries.filter({ $0.eventKind == "started" }).count == 1,
              started.endReason == nil else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return started
    }

    /// 既存の終了境界がある場合にduplicateまたはconflictを投げます。
    ///
    /// 責務: append-only終了境界への再追記を同一入力か差異ありかへ分類します。
    /// - Parameters:
    ///   - boundaries: sessionの境界レコード列。
    ///   - endedMicroseconds: 今回追記する終了microsecond。
    ///   - reason: 今回追記する終了理由。
    /// - Throws: 完全一致は `.duplicate`、差異は `.conflict`、破損は `.unavailable`。
    private func rejectExistingEndBoundary(
        in boundaries: [ConnectionSessionAcquisitionRawBoundaryRecord],
        endedMicroseconds: Int64,
        reason: ConnectionSessionEndReason
    ) throws {
        guard let existingEnd = boundaries.first(where: { $0.eventKind == "ended" }) else {
            return
        }
        guard boundaries.filter({ $0.eventKind == "ended" }).count == 1,
              let storedReason = existingEnd.endReason,
              ConnectionSessionEndReason(rawValue: storedReason) != nil else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        if existingEnd.occurredAtMicroseconds == endedMicroseconds,
           storedReason == reason.rawValue {
            throw ConnectionSessionAcquisitionRepositoryError.duplicate
        }
        throw ConnectionSessionAcquisitionRepositoryError.conflict
    }

    /// 境界レコード1件をDomainイベントへ変換します。
    ///
    /// 責務: eventKindとendReasonを検証して `AcquisitionRawBoundaryEvidence` へ復元します。
    /// - Parameter record: 変換対象の境界レコード。
    /// - Returns: Domain境界イベント。
    /// - Throws: 未知の種別またはreason不正時は `.unavailable`。
    private func makeBoundaryEvidence(
        _ record: ConnectionSessionAcquisitionRawBoundaryRecord
    ) throws -> AcquisitionRawBoundaryEvidence {
        let date = Date(timeIntervalSince1970: Double(record.occurredAtMicroseconds) / 1_000_000)
        switch record.eventKind {
        case "started" where record.endReason == nil:
            return .started(at: date)
        case "ended":
            guard let rawReason = record.endReason,
                  let reason = ConnectionSessionEndReason(rawValue: rawReason) else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            return .ended(at: date, reason: reason)
        default:
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }
}
