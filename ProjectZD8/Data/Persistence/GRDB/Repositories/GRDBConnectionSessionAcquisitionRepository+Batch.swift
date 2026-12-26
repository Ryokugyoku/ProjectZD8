import Foundation
import GRDB
import OSLog
import ZD8Domain

extension GRDBConnectionSessionAcquisitionRepository {
    /// 未確定batchとpolicy選択済みrequest列を原子的に保存します。
    ///
    /// 責務: 物理要求前のopen batch aggregateをcanonical readback付きで1回だけ作成します。
    /// - Parameters:
    ///   - evidence: terminal結果を持たないbatch開始証拠。
    ///   - sessionID: batchを所有するsession。
    /// - Throws: 重複、競合、親manifest欠落、または保存失敗。
    func beginBatch(
        _ evidence: AcquisitionBatchEvidence,
        for sessionID: ConnectionSessionID
    ) throws {
        do {
            try validateOpenBatchForBegin(evidence)
            let key = databaseKey(for: sessionID)
            try measuredWrite(
                operation: .batchOpenPersistence,
                context: AcquisitionPerformanceContext(
                    generation: evidence.generation,
                    batchOrdinal: evidence.identity.ordinal,
                    policyTick: evidence.policyTick
                )
            ) { database in
                try insertOpenBatch(evidence, sessionID: sessionID, sessionKey: key, database: database)
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("取得batch開始保存失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// selected-only requestをdispatch開始へ単調遷移させます。
    ///
    /// 責務: 1件の要求が物理送信処理へ進む直前のdurable境界を冪等に保存します。
    /// - Parameters:
    ///   - requestOrdinal: batch内要求順。
    ///   - batchIdentity: 親batch identity。
    ///   - sessionID: 親session。
    /// - Throws: request欠落、terminal済み競合、または保存失敗。
    func markRequestDispatchBegun(
        requestOrdinal: Int,
        in batchIdentity: AcquisitionBatchIdentity,
        for sessionID: ConnectionSessionID
    ) throws {
        do {
            try measuredWrite(
                operation: .requestDispatchPersistence,
                context: AcquisitionPerformanceContext(
                    batchOrdinal: batchIdentity.ordinal,
                    requestOrdinal: requestOrdinal
                )
            ) { database in
                let key = databaseKey(for: sessionID)
                guard let record = try ConnectionSessionAcquisitionPIDRequestRecord.fetchOne(
                    database,
                    key: ["sessionID": key, "batchOrdinal": batchIdentity.ordinal, "requestOrdinal": requestOrdinal]
                ) else {
                    throw ConnectionSessionAcquisitionRepositoryError.notFound
                }
                switch record.dispatchState {
                case PIDRequestDispatchState.dispatchBegun.rawValue:
                    throw ConnectionSessionAcquisitionRepositoryError.duplicate
                case PIDRequestDispatchState.selectedOnly.rawValue:
                    try database.execute(
                        sql: """
                            UPDATE connection_session_acquisition_pid_requests
                            SET dispatchState = 'dispatchBegun'
                            WHERE sessionID = ? AND batchOrdinal = ? AND requestOrdinal = ?
                            """,
                        arguments: [key, batchIdentity.ordinal, requestOrdinal]
                    )
                    guard database.changesCount == 1 else {
                        throw ConnectionSessionAcquisitionRepositoryError.unavailable
                    }
                default:
                    throw ConnectionSessionAcquisitionRepositoryError.conflict
                }
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("PID要求dispatch開始保存失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// 正応答Rawと対応するrequest terminal証拠を1 transactionで保存します。
    ///
    /// 責務: dispatch開始済み要求へRawを採番追記しresponded terminalを原子的に確定します。
    /// - Parameters:
    ///   - observation: 既存Raw表へ追加する未デコード正応答。
    ///   - valueOutcome: 取得時定義による値評価結果。
    ///   - elapsedNanoseconds: 要求開始から正応答観測までの単調経過時間。
    ///   - reasonCode: transcript原文を含まない承認済み分類理由code。
    ///   - requestOrdinal: batch内要求順。
    ///   - batchIdentity: 親batch identity。
    ///   - sessionID: batchとRawを所有するsession。
    /// - Returns: 採番済みRaw sequenceを参照するcanonical request evidence。
    /// - Throws: dispatch前、sealed、重複、競合、所有関係不一致、または保存失敗。
    func saveRespondedRequest(
        observation: OBDRawResponseObservation,
        valueOutcome: PIDRequestValueOutcome,
        elapsedNanoseconds: UInt64,
        reasonCode: String?,
        requestOrdinal: Int,
        in batchIdentity: AcquisitionBatchIdentity,
        for sessionID: ConnectionSessionID
    ) throws -> PIDRequestEvidence {
        do {
            try validateRespondedInputs(valueOutcome: valueOutcome, reasonCode: reasonCode)
            return try measuredWrite(
                operation: .respondedPersistence,
                context: AcquisitionPerformanceContext(
                    batchOrdinal: batchIdentity.ordinal,
                    requestOrdinal: requestOrdinal
                )
            ) { database in
                try persistRespondedRequest(
                    observation: observation,
                    valueOutcome: valueOutcome,
                    elapsedNanoseconds: elapsedNanoseconds,
                    reasonCode: reasonCode,
                    requestOrdinal: requestOrdinal,
                    batchIdentity: batchIdentity,
                    sessionID: sessionID,
                    database: database
                )
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("responded PID要求原子保存失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// Rawを持たないrequest terminal証拠を保存します。
    ///
    /// 責務: dispatch開始済み要求を確認済み非responded結果へcanonical readback付きで確定します。
    /// - Parameters:
    ///   - outcome: Rawを生成しない確認済みtransport結果。
    ///   - elapsedNanoseconds: 要求開始からterminal観測までの単調経過時間。回復時に不明なら `nil`。
    ///   - reasonCode: transcript原文を含まない承認済み分類理由code。
    ///   - requestOrdinal: batch内要求順。
    ///   - batchIdentity: 親batch identity。
    ///   - sessionID: batchを所有するsession。
    /// - Returns: Raw参照を持たないcanonical request evidence。
    /// - Throws: responded指定、dispatch前、sealed、重複、競合、または保存失敗。
    func saveNonRespondedRequest(
        outcome: PIDRequestTransportOutcome,
        elapsedNanoseconds: UInt64?,
        reasonCode: String?,
        requestOrdinal: Int,
        in batchIdentity: AcquisitionBatchIdentity,
        for sessionID: ConnectionSessionID
    ) throws -> PIDRequestEvidence {
        do {
            guard outcome != .responded, reasonCode?.isEmpty != true else {
                throw ConnectionSessionAcquisitionRepositoryError.conflict
            }
            return try measuredWrite(
                operation: .nonRespondedPersistence,
                context: AcquisitionPerformanceContext(
                    batchOrdinal: batchIdentity.ordinal,
                    requestOrdinal: requestOrdinal
                )
            ) { database in
                try persistNonRespondedRequest(
                    outcome: outcome,
                    elapsedNanoseconds: elapsedNanoseconds,
                    reasonCode: reasonCode,
                    requestOrdinal: requestOrdinal,
                    batchIdentity: batchIdentity,
                    sessionID: sessionID,
                    database: database
                )
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("非responded PID要求保存失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// terminal request列とbatch終端を1 transactionで確定します。
    ///
    /// 責務: 既存Raw FKを検証しながらpartialを含むrequest結果とbatch sealを原子的に追記します。
    /// - Parameters:
    ///   - evidence: terminal状態を持つbatch証拠。
    ///   - sessionID: 親session。
    /// - Throws: 開始欠落、Raw参照欠落、重複、競合、または保存失敗。
    func finishBatch(
        _ evidence: AcquisitionBatchEvidence,
        for sessionID: ConnectionSessionID
    ) throws {
        do {
            guard evidence.completionState != nil,
                  let completedAt = evidence.completedAt else {
                throw ConnectionSessionAcquisitionRepositoryError.conflict
            }
            let key = databaseKey(for: sessionID)
            try measuredWrite(
                operation: .batchSealPersistence,
                context: AcquisitionPerformanceContext(
                    generation: evidence.generation,
                    batchOrdinal: evidence.identity.ordinal,
                    policyTick: evidence.policyTick
                )
            ) { database in
                let stored = try validatedOpenBatchForFinish(
                    evidence,
                    sessionID: sessionID,
                    database: database
                )
                try reconcileTerminalRequests(
                    evidence: evidence,
                    storedRequests: stored.requests,
                    sessionKey: key,
                    database: database
                )
                try executeBatchSealAndVerify(
                    evidence,
                    completedAt: completedAt,
                    sessionID: sessionID,
                    sessionKey: key,
                    database: database
                )
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("取得batch終端保存失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// sessionの全batch evidenceをordinal順で復元します。
    ///
    /// 責務: 正規化batch/request行をpartial状態を保持したDomain証拠列へ変換します。
    /// - Parameter sessionID: 読取対象session。
    /// - Returns: batch ordinal昇順の証拠列。
    /// - Throws: 保存値破損または読取失敗。
    func batches(for sessionID: ConnectionSessionID) throws -> [AcquisitionBatchEvidence] {
        do {
            return try databaseQueue.read { database in
                let records = try ConnectionSessionAcquisitionBatchRecord
                    .filter(Column("sessionID") == databaseKey(for: sessionID))
                    .order(Column("batchOrdinal"))
                    .fetchAll(database)
                return try records.map { record in
                    guard let evidence = try batchEvidence(
                        sessionID: sessionID,
                        batchOrdinal: record.batchOrdinal,
                        database: database
                    ) else {
                        throw ConnectionSessionAcquisitionRepositoryError.unavailable
                    }
                    return evidence
                }
            }
        } catch let error as ConnectionSessionAcquisitionRepositoryError {
            throw error
        } catch {
            logger.error("取得batch読取失敗: \(String(describing: error), privacy: .private)")
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// `beginBatch` の入力前提を検証します。
    ///
    /// 責務: 未確定状態・選択評価完了・全要求selectedOnlyを保存前に確認します。
    private func validateOpenBatchForBegin(_ evidence: AcquisitionBatchEvidence) throws {
        guard evidence.completionState == nil,
              evidence.isSelectionEvaluationComplete,
              evidence.requests.allSatisfy({ $0.dispatchState == .selectedOnly }) else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
    }

    /// open batchと要求列を親transaction内で保存しcanonical readbackで検証します。
    ///
    /// 責務: 既存batchのduplicate/conflict分類、sealed manifest存在確認、挿入、readbackを行います。
    private func insertOpenBatch(
        _ evidence: AcquisitionBatchEvidence,
        sessionID: ConnectionSessionID,
        sessionKey: String,
        database: Database
    ) throws {
        if let stored = try batchEvidence(
            sessionID: sessionID,
            batchOrdinal: evidence.identity.ordinal,
            database: database
        ) {
            guard stored == evidence else {
                throw ConnectionSessionAcquisitionRepositoryError.conflict
            }
            throw ConnectionSessionAcquisitionRepositoryError.duplicate
        }
        guard try String.fetchOne(
            database,
            sql: "SELECT sessionID FROM connection_session_acquisition_manifests WHERE sessionID = ? AND isSealed = 1",
            arguments: [sessionKey]
        ) != nil else {
            throw ConnectionSessionAcquisitionRepositoryError.startEvidenceMissing
        }
        try ConnectionSessionAcquisitionBatchRecord(evidence: evidence, sessionID: sessionKey).insert(database)
        for request in evidence.requests {
            try ConnectionSessionAcquisitionPIDRequestRecord(
                request: request,
                sessionID: sessionKey,
                batchOrdinal: evidence.identity.ordinal
            ).insert(database)
        }
        guard try batchEvidence(
            sessionID: sessionID,
            batchOrdinal: evidence.identity.ordinal,
            database: database
        ) == evidence else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
    }

    /// `finishBatch` 対象の既存batchを取得し開始欠落・重複・競合を判定します。
    ///
    /// 責務: 保存済みbatchの読取結果を1回だけ取得し、以降のrequest照合で再利用できる形で返します。
    private func validatedOpenBatchForFinish(
        _ evidence: AcquisitionBatchEvidence,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> AcquisitionBatchEvidence {
        guard let stored = try batchEvidence(
            sessionID: sessionID,
            batchOrdinal: evidence.identity.ordinal,
            database: database
        ) else {
            throw ConnectionSessionAcquisitionRepositoryError.startEvidenceMissing
        }
        if stored.completionState != nil {
            guard stored == evidence else {
                throw ConnectionSessionAcquisitionRepositoryError.conflict
            }
            throw ConnectionSessionAcquisitionRepositoryError.duplicate
        }
        guard stored.identity == evidence.identity,
              stored.generation == evidence.generation,
              stored.policyTick == evidence.policyTick,
              stored.isSelectionEvaluationComplete == evidence.isSelectionEvaluationComplete,
              stored.startedAt == evidence.startedAt,
              stored.requests.count == evidence.requests.count else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        return stored
    }

    /// 取得済みrequest辞書を使ってterminal要求の整合確認と更新を行います（N+1回避）。
    ///
    /// 責務: `batchEvidence` で取得済みのrequest一覧を `requestOrdinal` 辞書で引き当て、重複DB照会なしで更新します。
    private func reconcileTerminalRequests(
        evidence: AcquisitionBatchEvidence,
        storedRequests: [PIDRequestEvidence],
        sessionKey: String,
        database: Database
    ) throws {
        let storedByOrdinal = Dictionary(uniqueKeysWithValues: storedRequests.map { ($0.requestOrdinal, $0) })
        for request in evidence.requests where request.dispatchState == .terminal {
            guard let current = storedByOrdinal[request.requestOrdinal] else {
                throw ConnectionSessionAcquisitionRepositoryError.conflict
            }
            try applyTerminalRequestTransition(
                current: current,
                target: request,
                sessionKey: sessionKey,
                batchIdentity: evidence.identity,
                database: database
            )
        }
    }

    /// 単一requestの既存状態に応じてterminal更新または一致確認を行います。
    ///
    /// 責務: 既terminalは完全一致のみ許容し、dispatchBegunはterminalへ更新します。
    private func applyTerminalRequestTransition(
        current: PIDRequestEvidence,
        target: PIDRequestEvidence,
        sessionKey: String,
        batchIdentity: AcquisitionBatchIdentity,
        database: Database
    ) throws {
        if current.dispatchState == .terminal {
            guard current == target else {
                throw ConnectionSessionAcquisitionRepositoryError.conflict
            }
            return
        }
        guard current.dispatchState == .dispatchBegun else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        try updateTerminalRequest(
            target,
            sessionKey: sessionKey,
            batchIdentity: batchIdentity,
            database: database
        )
    }

    /// batch行をsealedへ更新しcanonical readbackで一致を確認します。
    ///
    /// 責務: `isSealed = 0` 条件付き更新の件数と最終保存状態の完全一致を検証します。
    private func executeBatchSealAndVerify(
        _ evidence: AcquisitionBatchEvidence,
        completedAt: Date,
        sessionID: ConnectionSessionID,
        sessionKey: String,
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
                try canonicalMicroseconds(for: completedAt),
                evidence.failure?.rawValue,
                sessionKey,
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
}
