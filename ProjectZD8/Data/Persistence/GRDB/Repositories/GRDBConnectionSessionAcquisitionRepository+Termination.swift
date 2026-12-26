import Foundation
import GRDB
import OSLog
import ZD8Domain

extension GRDBConnectionSessionAcquisitionRepository {
    /// 現在session、open batch、取得終了境界を1 transactionで確定します。
    ///
    /// 責務: 1件の接続sessionを未確定batchの失敗sealを含む原子的な終了状態へ変換します。
    /// - Parameters:
    ///   - session: 終了直前の現在session。
    ///   - endedAt: sessionと取得境界へ共通で使用する終了日時。
    ///   - reason: 接続と取得が停止した直接原因。
    /// - Returns: transaction内でcanonical readbackした終了済みsession。
    /// - Throws: session不在、競合、取得境界不正、またはSQLite失敗。
    func finishSessionAcquisition(
        _ session: ConnectionSession,
        endedAt: Date,
        reason: ConnectionSessionEndReason
    ) throws -> ConnectionSession {
        do {
            return try measuredWrite(operation: .sessionTerminationPersistence) { database in
                try sealOpenBatchesAfterAcquisitionFailure(
                    sessionID: session.id,
                    completedAt: endedAt,
                    database: database
                )
                try appendEndIfAcquisitionStarted(
                    sessionID: session.id,
                    endedAt: endedAt,
                    reason: reason,
                    database: database
                )
                return try finishSessionRecord(
                    session,
                    endedAt: endedAt,
                    reason: reason,
                    database: database
                )
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("接続session取得終了失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// アカウントに残る未終了sessionとopen取得証拠を1 transactionで回復します。
    ///
    /// 責務: process終了後に残った全sessionを決定的な異常終了状態へ変換します。
    /// - Parameters:
    ///   - accountIdentifier: 回復対象sessionの所有アカウント。
    ///   - recoveredAt: 回復結果へ固定する終了日時。
    /// - Returns: 今回回復した終了済みsession。
    /// - Throws: 保存値不正またはSQLite回復失敗。
    func recoverInterruptedSessionAcquisitions(
        for accountIdentifier: String,
        recoveredAt: Date
    ) throws -> [ConnectionSession] {
        do {
            return try measuredWrite(operation: .terminationRecoveryPersistence) { database in
                let records = try ConnectionSessionRecord
                    .filter(Column("accountIdentifier") == accountIdentifier && Column("endedAt") == nil)
                    .order(Column("startedAt"))
                    .fetchAll(database)
                return try records.map { record in
                    guard let session = record.makeDomainSession() else {
                        throw ConnectionSessionAcquisitionRepositoryError.unavailable
                    }
                    return try finishInterrupted(session, endedAt: recoveredAt, database: database)
                }
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("中断session取得回復失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// process終了後に残った1件のsessionのopen batchだけを1 transactionで回復します。
    ///
    /// 責務: 猶予内で続行可能なsessionの未確定batchを再送なしのtermination証拠へ確定します。
    /// - Parameters:
    ///   - sessionID: 回復対象session。
    ///   - completedAt: batchの終端を確定する日時。
    /// - Throws: 保存値不正またはSQLite回復失敗。
    func sealInterruptedBatches(for sessionID: ConnectionSessionID, completedAt: Date) throws {
        do {
            try measuredWrite(operation: .terminationRecoveryPersistence) { database in
                try recoverOpenBatchesAfterProcessTermination(
                    sessionID: sessionID,
                    completedAt: completedAt,
                    database: database
                )
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("中断session batch回復失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// process終了後に残った1件のsessionを1 transactionで指定日時の異常終了へ確定します。
    ///
    /// 責務: 猶予を超えたsessionのopen batch回復・終了境界・session終了を部分成功なしで保存します。
    /// - Parameters:
    ///   - session: 終了する未終了session。
    ///   - endedAt: sessionと取得境界へ共通で使用する終了日時。
    /// - Returns: transaction内でcanonical readbackした終了済みsession。
    /// - Throws: session不在・既終了、保存値不正、またはSQLite回復失敗。
    func finishInterruptedSessionAcquisition(_ session: ConnectionSession, endedAt: Date) throws -> ConnectionSession {
        do {
            return try measuredWrite(operation: .terminationRecoveryPersistence) { database in
                try finishInterrupted(session, endedAt: endedAt, database: database)
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("中断session終了失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// 親transaction内で1件の中断sessionをopen batch回復付きで異常終了させます。
    ///
    /// 責務: アカウント単位の回復と1件単位の回復で同じ終了手順を共有します。
    private func finishInterrupted(
        _ session: ConnectionSession,
        endedAt: Date,
        database: Database
    ) throws -> ConnectionSession {
        try recoverOpenBatchesAfterProcessTermination(sessionID: session.id, completedAt: endedAt, database: database)
        try appendEndIfAcquisitionStarted(
            sessionID: session.id,
            endedAt: endedAt,
            reason: .unexpectedTermination,
            database: database
        )
        return try finishSessionRecord(session, endedAt: endedAt, reason: .unexpectedTermination, database: database)
    }

    /// graceful終了時に残ったopen batchをpersistence failureとしてsealします。
    ///
    /// 責務: session終了直前の未確定batchを新しい物理結果を推測せず失敗状態へ閉じます。
    private func sealOpenBatchesAfterAcquisitionFailure(
        sessionID: ConnectionSessionID,
        completedAt: Date,
        database: Database
    ) throws {
        let records = try openBatchRecords(sessionID: sessionID, database: database)
        for record in records {
            guard let open = try batchEvidence(
                sessionID: sessionID,
                batchOrdinal: record.batchOrdinal,
                database: database
            ) else { throw ConnectionSessionAcquisitionRepositoryError.unavailable }
            let terminal = try AcquisitionBatchEvidence(
                identity: open.identity,
                generation: open.generation,
                policyTick: open.policyTick,
                isSelectionEvaluationComplete: open.isSelectionEvaluationComplete,
                startedAt: open.startedAt,
                completionState: .failed,
                completedAt: max(completedAt, open.startedAt),
                failure: .persistenceFailure,
                requests: open.requests
            )
            try sealBatch(terminal, sessionID: sessionID, database: database)
        }
    }

    /// process終了後のdispatch済み要求をunknownへ変換してopen batchをsealします。
    ///
    /// 責務: 1件のsessionに残る全open batchを再送なしのtermination証拠へ変換します。
    private func recoverOpenBatchesAfterProcessTermination(
        sessionID: ConnectionSessionID,
        completedAt: Date,
        database: Database
    ) throws {
        let records = try openBatchRecords(sessionID: sessionID, database: database)
        for record in records {
            guard let open = try batchEvidence(
                sessionID: sessionID,
                batchOrdinal: record.batchOrdinal,
                database: database
            ) else { throw ConnectionSessionAcquisitionRepositoryError.unavailable }
            var requests = open.requests
            for request in open.requests where request.dispatchState == .dispatchBegun {
                let terminal = try PIDRequestEvidence(
                    requestOrdinal: request.requestOrdinal,
                    manifestPIDOrdinal: request.manifestPIDOrdinal,
                    dispatchState: .terminal,
                    transportOutcome: .unknownAfterTermination,
                    valueOutcome: .notEvaluated,
                    rawSequence: nil,
                    elapsedNanoseconds: nil,
                    reasonCode: "process_terminated_after_dispatch"
                )
                try updateTerminalRequest(
                    terminal,
                    sessionKey: databaseKey(for: sessionID),
                    batchIdentity: open.identity,
                    database: database
                )
                requests[request.requestOrdinal] = terminal
            }
            let terminal = try AcquisitionBatchEvidence(
                identity: open.identity,
                generation: open.generation,
                policyTick: open.policyTick,
                isSelectionEvaluationComplete: open.isSelectionEvaluationComplete,
                startedAt: open.startedAt,
                completionState: .terminatedUnknown,
                completedAt: max(completedAt, open.startedAt),
                failure: .processTerminated,
                requests: requests
            )
            try sealBatch(terminal, sessionID: sessionID, database: database)
        }
    }

    /// sessionの未seal batch行をordinal順で返します。
    ///
    /// 責務: 1件のsessionから回復対象のopen batchだけを安定順で選択します。
    private func openBatchRecords(
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> [ConnectionSessionAcquisitionBatchRecord] {
        try ConnectionSessionAcquisitionBatchRecord
            .filter(Column("sessionID") == databaseKey(for: sessionID) && Column("isSealed") == false)
            .order(Column("batchOrdinal"))
            .fetchAll(database)
    }

    /// 親transaction内で1件のterminal batchをcanonical readback付きでsealします。
    ///
    /// 責務: 回復済みbatch終端を既存request列との整合確認後に確定します。
    private func sealBatch(
        _ evidence: AcquisitionBatchEvidence,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws {
        try database.execute(
            sql: """
                UPDATE connection_session_acquisition_batches
                SET completionState = ?, completedAtMicroseconds = ?, failureCode = ?, isSealed = 1
                WHERE sessionID = ? AND batchOrdinal = ? AND isSealed = 0
                """,
            arguments: [
                evidence.completionState?.rawValue,
                try evidence.completedAt.map(canonicalMicroseconds),
                evidence.failure?.rawValue,
                databaseKey(for: sessionID),
                evidence.identity.ordinal
            ]
        )
        guard database.changesCount == 1,
              try batchEvidence(
                sessionID: sessionID,
                batchOrdinal: evidence.identity.ordinal,
                database: database
              ) == evidence else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// manifest開始済みsessionへ終了境界を親transaction内で追記します。
    ///
    /// 責務: 取得開始の有無を保ったまま存在する取得だけへ終了境界を追加します。
    private func appendEndIfAcquisitionStarted(
        sessionID: ConnectionSessionID,
        endedAt: Date,
        reason: ConnectionSessionEndReason,
        database: Database
    ) throws {
        let boundaries = try boundaryRecords(sessionID: sessionID, database: database)
        guard let started = boundaries.first(where: { $0.eventKind == "started" }) else {
            guard boundaries.isEmpty else { throw ConnectionSessionAcquisitionRepositoryError.unavailable }
            return
        }
        let endedMicroseconds = try canonicalMicroseconds(for: endedAt)
        if let ended = boundaries.first(where: { $0.eventKind == "ended" }) {
            guard ended.occurredAtMicroseconds == endedMicroseconds,
                  ended.endReason == reason.rawValue else {
                throw ConnectionSessionAcquisitionRepositoryError.conflict
            }
            return
        }
        guard endedMicroseconds >= started.occurredAtMicroseconds else {
            throw ConnectionSessionAcquisitionRepositoryError.endBeforeStart
        }
        try ConnectionSessionAcquisitionRawBoundaryRecord(
            sessionID: databaseKey(for: sessionID),
            eventKind: "ended",
            occurredAtMicroseconds: endedMicroseconds,
            endReason: reason.rawValue
        ).insert(database)
    }

    /// 現在sessionを親transaction内で終了しcanonical値を返します。
    ///
    /// 責務: 1件の未終了sessionへ終了日時と理由を保存して同じ行を復元します。
    private func finishSessionRecord(
        _ session: ConnectionSession,
        endedAt: Date,
        reason: ConnectionSessionEndReason,
        database: Database
    ) throws -> ConnectionSession {
        let key = databaseKey(for: session.id)
        guard let stored = try ConnectionSessionRecord.fetchOne(database, key: key),
              stored.endedAt == nil,
              let storedDomain = stored.makeDomainSession() else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        let expected = try GRDBConnectionSessionRawLogAppender.finishedSessionRecord(
            from: session,
            stored: stored,
            storedDomain: storedDomain,
            endedAt: endedAt,
            reason: reason,
            database: database
        )
        try expected.save(database)
        // 日時列はSQLiteの保存精度(millisecond)へ丸められるため、Domain値ではなく保存表現同士で照合します。
        guard let stored = try ConnectionSessionRecord.fetchOne(database, key: key),
              try stored.databaseDictionary == expected.databaseDictionary,
              let readback = stored.makeDomainSession() else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return readback
    }
}
