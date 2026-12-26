import Foundation
import GRDB
import ZD8Domain

extension GRDBConnectionSessionAcquisitionRepository {
    /// responded保存入力の評価種別と理由codeを検証します。
    ///
    /// 責務: 承認済み `valueOutcome` 集合と空文字でない `reasonCode` を確認します。
    func validateRespondedInputs(
        valueOutcome: PIDRequestValueOutcome,
        reasonCode: String?
    ) throws {
        let allowedOutcomes: Set<PIDRequestValueOutcome> = [
            .notEvaluated,
            .decodedValid,
            .decodeFailure,
            .invalidValue
        ]
        guard allowedOutcomes.contains(valueOutcome),
              reasonCode?.isEmpty != true else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
    }

    /// 親transaction内でresponded Rawとrequest terminalを原子的に保存します。
    ///
    /// 責務: 所有関係・retry分類・Raw採番・terminal更新・canonical readbackを一貫実行します。
    func persistRespondedRequest(
        observation: OBDRawResponseObservation,
        valueOutcome: PIDRequestValueOutcome,
        elapsedNanoseconds: UInt64,
        reasonCode: String?,
        requestOrdinal: Int,
        batchIdentity: AcquisitionBatchIdentity,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> PIDRequestEvidence {
        let key = databaseKey(for: sessionID)
        let stored = try requestForTerminalTransition(
            requestOrdinal: requestOrdinal,
            batchIdentity: batchIdentity,
            sessionID: sessionID,
            database: database
        )
        guard try requestMatchesManifest(
            observation.request,
            manifestPIDOrdinal: stored.manifestPIDOrdinal,
            sessionKey: key,
            database: database
        ) else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        if stored.dispatchState == .terminal {
            try classifyRespondedRetry(
                stored: stored,
                observation: observation,
                valueOutcome: valueOutcome,
                elapsedNanoseconds: elapsedNanoseconds,
                reasonCode: reasonCode,
                sessionID: sessionID,
                database: database
            )
        }
        guard stored.dispatchState == .dispatchBegun else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        let rawEntry = try GRDBConnectionSessionRawLogAppender().appendNextSequence(
            observation,
            to: sessionID,
            in: database
        )
        let expected = try PIDRequestEvidence(
            requestOrdinal: requestOrdinal,
            manifestPIDOrdinal: stored.manifestPIDOrdinal,
            dispatchState: .terminal,
            transportOutcome: .responded,
            valueOutcome: valueOutcome,
            rawSequence: rawEntry.sequence,
            elapsedNanoseconds: elapsedNanoseconds,
            reasonCode: reasonCode
        )
        try updateTerminalRequest(expected, sessionKey: key, batchIdentity: batchIdentity, database: database)
        return try verifyRespondedReadback(
            expected: expected,
            rawEntry: rawEntry,
            batchIdentity: batchIdentity,
            sessionID: sessionID,
            database: database
        )
    }

    /// 親transaction内で非responded request terminalを保存・検証します。
    ///
    /// 責務: 既terminalのduplicate/conflict分類、dispatchBegun検証、更新、readbackを行います。
    func persistNonRespondedRequest(
        outcome: PIDRequestTransportOutcome,
        elapsedNanoseconds: UInt64?,
        reasonCode: String?,
        requestOrdinal: Int,
        batchIdentity: AcquisitionBatchIdentity,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> PIDRequestEvidence {
        let key = databaseKey(for: sessionID)
        let stored = try requestForTerminalTransition(
            requestOrdinal: requestOrdinal,
            batchIdentity: batchIdentity,
            sessionID: sessionID,
            database: database
        )
        let expected = try PIDRequestEvidence(
            requestOrdinal: requestOrdinal,
            manifestPIDOrdinal: stored.manifestPIDOrdinal,
            dispatchState: .terminal,
            transportOutcome: outcome,
            valueOutcome: .notEvaluated,
            rawSequence: nil,
            elapsedNanoseconds: elapsedNanoseconds,
            reasonCode: reasonCode
        )
        if stored.dispatchState == .terminal {
            guard stored == expected else {
                throw ConnectionSessionAcquisitionRepositoryError.conflict
            }
            throw ConnectionSessionAcquisitionRepositoryError.duplicate
        }
        guard stored.dispatchState == .dispatchBegun else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        try updateTerminalRequest(expected, sessionKey: key, batchIdentity: batchIdentity, database: database)
        guard let canonical = try storedRequest(
            requestOrdinal: requestOrdinal,
            batchIdentity: batchIdentity,
            sessionID: sessionID,
            database: database
        ), canonical == expected else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return canonical
    }

    /// request evidenceをterminal列へ単調更新します。
    ///
    /// 責務: 1件のcanonical terminal証拠を未seal request行へ反映します。
    func updateTerminalRequest(
        _ evidence: PIDRequestEvidence,
        sessionKey: String,
        batchIdentity: AcquisitionBatchIdentity,
        database: Database
    ) throws {
        try database.execute(
            sql: """
                UPDATE connection_session_acquisition_pid_requests
                SET dispatchState = ?, transportOutcome = ?, valueOutcome = ?, rawSequence = ?,
                    elapsedNanoseconds = ?, reasonCode = ?, isSealed = 1
                WHERE sessionID = ? AND batchOrdinal = ? AND requestOrdinal = ? AND isSealed = 0
                """,
            arguments: [
                evidence.dispatchState.rawValue,
                evidence.transportOutcome?.rawValue,
                evidence.valueOutcome.rawValue,
                evidence.rawSequence,
                try evidence.elapsedNanoseconds.map(exactInt64),
                evidence.reasonCode,
                sessionKey,
                batchIdentity.ordinal,
                evidence.requestOrdinal
            ]
        )
        guard database.changesCount == 1 else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
    }

    /// 正規化行から1件のbatch evidenceを復元します。
    ///
    /// 責務: batch rowとrequest row列をDomain不変条件で検証したaggregateへ変換します。
    func batchEvidence(
        sessionID: ConnectionSessionID,
        batchOrdinal: Int64,
        database: Database
    ) throws -> AcquisitionBatchEvidence? {
        let key = databaseKey(for: sessionID)
        guard let batch = try ConnectionSessionAcquisitionBatchRecord.fetchOne(
            database,
            key: ["sessionID": key, "batchOrdinal": batchOrdinal]
        ) else { return nil }
        let requestRecords = try ConnectionSessionAcquisitionPIDRequestRecord
            .filter(Column("sessionID") == key && Column("batchOrdinal") == batchOrdinal)
            .order(Column("requestOrdinal"))
            .fetchAll(database)
        let requests = try requestRecords.map(requestEvidence)
        guard let generation = UInt(exactly: batch.generation),
              let policyTick = UInt(exactly: batch.policyTick) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        let completionState = try batch.completionState.map { raw -> AcquisitionBatchCompletionState in
            guard let value = AcquisitionBatchCompletionState(rawValue: raw) else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            return value
        }
        let failure = try batch.failureCode.map { raw -> AcquisitionBatchFailure in
            guard let value = AcquisitionBatchFailure(rawValue: raw) else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            return value
        }
        return try AcquisitionBatchEvidence(
            identity: AcquisitionBatchIdentity(ordinal: batch.batchOrdinal),
            generation: generation,
            policyTick: policyTick,
            isSelectionEvaluationComplete: batch.selectionEvaluationComplete,
            startedAt: Date(timeIntervalSince1970: Double(batch.startedAtMicroseconds) / 1_000_000),
            completionState: completionState,
            completedAt: batch.completedAtMicroseconds.map {
                Date(timeIntervalSince1970: Double($0) / 1_000_000)
            },
            failure: failure,
            requests: requests
        )
    }

    /// terminal遷移対象の親manifest、open batch、requestを読み取ります。
    ///
    /// 責務: 1件のrequest terminal書込前提を保存済み所有関係とseal状態から検証します。
    private func requestForTerminalTransition(
        requestOrdinal: Int,
        batchIdentity: AcquisitionBatchIdentity,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> PIDRequestEvidence {
        let key = databaseKey(for: sessionID)
        guard try String.fetchOne(
            database,
            sql: "SELECT sessionID FROM connection_session_acquisition_manifests WHERE sessionID = ? AND isSealed = 1",
            arguments: [key]
        ) != nil,
              let batch = try ConnectionSessionAcquisitionBatchRecord.fetchOne(
                database,
                key: ["sessionID": key, "batchOrdinal": batchIdentity.ordinal]
              ) else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        guard let request = try storedRequest(
            requestOrdinal: requestOrdinal,
            batchIdentity: batchIdentity,
            sessionID: sessionID,
            database: database
        ) else {
            throw ConnectionSessionAcquisitionRepositoryError.notFound
        }
        guard !batch.isSealed || request.dispatchState == .terminal else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        return request
    }

    /// manifest ordered PID位置とRaw observation要求の一致を確認します。
    ///
    /// 責務: request evidenceが参照するmanifest PIDをRawのService/PID所有関係と照合します。
    private func requestMatchesManifest(
        _ request: OBDPIDRequest,
        manifestPIDOrdinal: Int,
        sessionKey: String,
        database: Database
    ) throws -> Bool {
        guard let row = try Row.fetchOne(
            database,
            sql: """
                SELECT service, pid, header, headerKey
                FROM connection_session_acquisition_ordered_pids
                WHERE sessionID = ? AND ordinal = ?
                """,
            arguments: [sessionKey, manifestPIDOrdinal]
        ) else { return false }
        return Self.orderedRowMatches(row, request: request)
    }

    /// 既存responded terminalへのretryをduplicateまたはconflictへ分類します。
    ///
    /// 責務: 保存済みRawとrequest evidenceをretry入力の全semantic fieldへ照合します。
    private func classifyRespondedRetry(
        stored: PIDRequestEvidence,
        observation: OBDRawResponseObservation,
        valueOutcome: PIDRequestValueOutcome,
        elapsedNanoseconds: UInt64,
        reasonCode: String?,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> Never {
        let evidenceMatches = stored.transportOutcome == .responded
            && stored.valueOutcome == valueOutcome
            && stored.elapsedNanoseconds == elapsedNanoseconds
            && stored.reasonCode == reasonCode
        guard evidenceMatches,
              let sequence = stored.rawSequence,
              let raw = try rawEntryForSequence(sequence, sessionID: sessionID, database: database),
              rawObservationMatches(raw: raw, observation: observation) else {
            throw ConnectionSessionAcquisitionRepositoryError.conflict
        }
        throw ConnectionSessionAcquisitionRepositoryError.duplicate
    }

    /// 保存済みRaw entryとretry入力observationの全semantic field一致を判定します。
    ///
    /// 責務: 時刻・経過時間・要求・payloadの4項目一致を確認します。
    private func rawObservationMatches(
        raw: ConnectionSessionRawLogEntry,
        observation: OBDRawResponseObservation
    ) -> Bool {
        raw.observedAt.databaseValue == observation.observedAt.databaseValue
            && raw.batchElapsedNanoseconds == observation.batchElapsedNanoseconds
            && raw.request == observation.request
            && raw.payload == observation.payload
    }

    /// 保存済みresponded requestとRaw entryのcanonical readbackを検証します。
    ///
    /// 責務: 保存直後のrequestおよびRawが保存精度で完全一致することを確認します。
    private func verifyRespondedReadback(
        expected: PIDRequestEvidence,
        rawEntry: ConnectionSessionRawLogEntry,
        batchIdentity: AcquisitionBatchIdentity,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> PIDRequestEvidence {
        guard let canonical = try storedRequest(
            requestOrdinal: expected.requestOrdinal,
            batchIdentity: batchIdentity,
            sessionID: sessionID,
            database: database
        ), canonical == expected,
              let storedRaw = try rawEntryForSequence(rawEntry.sequence, sessionID: sessionID, database: database),
              try rawEntriesMatchAtStoragePrecision(storedRaw, rawEntry, sessionID: sessionID) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return canonical
    }

    /// 保存済み1件のrequest evidenceを復元します。
    ///
    /// 責務: request主キーをDomain不変条件で検証したcanonical evidenceへ変換します。
    private func storedRequest(
        requestOrdinal: Int,
        batchIdentity: AcquisitionBatchIdentity,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> PIDRequestEvidence? {
        guard let record = try ConnectionSessionAcquisitionPIDRequestRecord.fetchOne(
            database,
            key: [
                "sessionID": databaseKey(for: sessionID),
                "batchOrdinal": batchIdentity.ordinal,
                "requestOrdinal": requestOrdinal
            ]
        ) else { return nil }
        return try requestEvidence(from: record)
    }

    /// 2件のRaw entryをSQLite保存表現の精度で比較します。
    ///
    /// 責務: 日時列のmillisecond丸めを除いた全保存列が一致するかを判定します。
    private func rawEntriesMatchAtStoragePrecision(
        _ lhs: ConnectionSessionRawLogEntry,
        _ rhs: ConnectionSessionRawLogEntry,
        sessionID: ConnectionSessionID
    ) throws -> Bool {
        try ConnectionSessionRawLogRecord(entry: lhs, sessionID: sessionID).databaseDictionary
            == ConnectionSessionRawLogRecord(entry: rhs, sessionID: sessionID).databaseDictionary
    }

    /// 保存済みRaw sequenceをDomain entryへ復元します。
    ///
    /// 責務: session内Raw主キーを検証済み未デコードentryへ変換します。
    private func rawEntryForSequence(
        _ sequence: Int64,
        sessionID: ConnectionSessionID,
        database: Database
    ) throws -> ConnectionSessionRawLogEntry? {
        guard let record = try ConnectionSessionRawLogRecord.fetchOne(
            database,
            key: ["sessionID": databaseKey(for: sessionID), "sequence": sequence]
        ) else { return nil }
        guard let entry = record.makeDomainEntry() else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return entry
    }

    /// GRDB request行をDomain evidenceへ復元します。
    ///
    /// 責務: 1件のrequest保存値をenumと整数範囲検証済みDomain値へ変換します。
    private func requestEvidence(
        from record: ConnectionSessionAcquisitionPIDRequestRecord
    ) throws -> PIDRequestEvidence {
        guard let dispatchState = PIDRequestDispatchState(rawValue: record.dispatchState),
              let valueOutcome = PIDRequestValueOutcome(rawValue: record.valueOutcome) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        let elapsed: UInt64?
        if let storedElapsed = record.elapsedNanoseconds {
            guard let converted = UInt64(exactly: storedElapsed) else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            elapsed = converted
        } else {
            elapsed = nil
        }
        let transportOutcome = try record.transportOutcome.map { raw -> PIDRequestTransportOutcome in
            guard let value = PIDRequestTransportOutcome(rawValue: raw) else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            return value
        }
        return try PIDRequestEvidence(
            requestOrdinal: record.requestOrdinal,
            manifestPIDOrdinal: record.manifestPIDOrdinal,
            dispatchState: dispatchState,
            transportOutcome: transportOutcome,
            valueOutcome: valueOutcome,
            rawSequence: record.rawSequence,
            elapsedNanoseconds: elapsed,
            reasonCode: record.reasonCode
        )
    }
}
