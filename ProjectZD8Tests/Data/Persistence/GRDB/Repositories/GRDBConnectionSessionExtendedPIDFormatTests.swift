import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// GRDB 永続化・終了・保存・読込・削除境界における `requiresExtendedPIDFormat` 整合性と安全補正を検証します。
@MainActor
final class GRDBConnectionSessionExtendedPIDFormatTests: XCTestCase {
    /// `insertNumbered` が拡張 PID 時にフラグを立て、既存の `metadataPendingPublish` を保持します。
    ///
    /// 責務: Raw チャンク追記時に再公開待ちフラグが消えず、標準 PID のみなら `false` を保つことを確認します。
    func testInsertNumberedSetsExtendedFlagAndPreservesMetadataPendingPublish() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let extSession = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 10))
        let stdSession = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 20))
        try fixtures.repository.save(extSession)
        try fixtures.repository.save(stdSession)
        try fixtures.updateSessionRow([Column("metadataPendingPublish").set(to: true)], id: extSession.id)
        try fixtures.updateSessionRow([Column("metadataPendingPublish").set(to: true)], id: stdSession.id)

        let appender = GRDBConnectionSessionRawLogAppender()
        try fixtures.queue.write { database in
            try appender.insertNumbered([], into: extSession, in: database)
            try appender.insertNumbered([Self.makeRaw(sequence: 0, service: 0x22, pid: 0x10)], into: extSession, in: database)
            try appender.insertNumbered([Self.makeRaw(sequence: 0, service: 0x01, pid: 255)], into: stdSession, in: database)
        }

        let extRecord = try fixtures.storedRecord(extSession.id)
        let stdRecord = try fixtures.storedRecord(stdSession.id)
        XCTAssertTrue(extRecord.requiresExtendedPIDFormat)
        XCTAssertTrue(extRecord.metadataPendingPublish)
        XCTAssertFalse(stdRecord.requiresExtendedPIDFormat)
        XCTAssertTrue(stdRecord.metadataPendingPublish)
    }

    /// `finishSessionAcquisition` が全終了理由で永続済み拡張 PID から `true` を確定・維持します。
    ///
    /// 責務: インメモリ `requiresExtendedPIDFormat == false` のままでも全終了経路で `true`・集計・`metadataPendingPublish` が保持されることを確認します。
    func testFinishSessionRecordDeterminesExtendedFlagAcrossAllEndReasons() throws {
        let reasons: [ConnectionSessionEndReason] = [
            .userDisconnected, .vehicleNoResponse, .connectionLost,
            .acquisitionFailed, .superseded, .accountSignedOut
        ]
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let acquisition = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: fixtures.queue)

        for (index, reason) in reasons.enumerated() {
            let start = Date(timeIntervalSince1970: 100 + Double(index) * 100)
            let session = ConnectionSession(accountIdentifier: "account", startedAt: start)
            try fixtures.repository.save(session)
            try fixtures.updateSessionRow([Column("metadataPendingPublish").set(to: true)], id: session.id)
            try Self.insertRawRow(sessionID: session.id, service: 0x22, pid: 0x10, header: nil, in: fixtures.queue)
            try fixtures.updateSessionRow([Column("requiresExtendedPIDFormat").set(to: false)], id: session.id)

            var inMemoryFalse = session
            inMemoryFalse.requiresExtendedPIDFormat = false
            inMemoryFalse.acquisitionLoadSummary = nil
            let finished = try acquisition.finishSessionAcquisition(
                inMemoryFalse,
                endedAt: start.addingTimeInterval(30),
                reason: reason
            )
            let record = try fixtures.storedRecord(session.id)
            XCTAssertTrue(finished.requiresExtendedPIDFormat, "reason=\(reason)")
            XCTAssertTrue(record.requiresExtendedPIDFormat, "reason=\(reason)")
            XCTAssertTrue(record.metadataPendingPublish, "reason=\(reason)")
        }

        let stdSession = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 2_000))
        try fixtures.repository.save(stdSession)
        try Self.insertRawRow(sessionID: stdSession.id, service: 0x01, pid: 255, header: nil, in: fixtures.queue)
        let stdFinished = try acquisition.finishSessionAcquisition(
            stdSession, endedAt: Date(timeIntervalSince1970: 2_020), reason: .vehicleNoResponse
        )
        XCTAssertFalse(stdFinished.requiresExtendedPIDFormat)
        XCTAssertThrowsError(
            try acquisition.finishSessionAcquisition(stdSession, endedAt: Date(timeIntervalSince1970: 2_030), reason: .userDisconnected)
        ) { XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .conflict) }
    }

    /// `finishSessionRecord` が未設定の `acquisitionLoadSummary` と `drivingKPI` を引き継ぎます。
    ///
    /// 責務: 終了時の集計補完と KPI 引き継ぎが拡張 PID 補正と同時に機能することを確認します。
    func testFinishSessionRecordPreservesExistingKPIAndLoadSummary() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let acquisition = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: fixtures.queue)
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 7_200, computedAt: Date(timeIntervalSince1970: 200))
        let load = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 12, completedBatchCount: 3, averageRoundDurationSeconds: 0.4,
            effectiveStandardHighRateHz: 10, hasExtendedHeaderPID: true,
            activePIDCount: 4, highFrequencyPIDCount: 2, isRateDegradedOrHighLoad: false
        )
        let seeded = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            drivingKPI: kpi,
            acquisitionLoadSummary: load,
            requiresExtendedPIDFormat: false
        )
        try fixtures.repository.save(seeded)
        try Self.insertRawRow(sessionID: seeded.id, service: 0x01, pid: 256, header: nil, in: fixtures.queue)

        let inMemory = ConnectionSession(id: seeded.id, accountIdentifier: "account", startedAt: seeded.startedAt)
        let finished = try acquisition.finishSessionAcquisition(
            inMemory, endedAt: Date(timeIntervalSince1970: 150), reason: .connectionLost
        )
        XCTAssertTrue(finished.requiresExtendedPIDFormat)
        XCTAssertEqual(finished.drivingKPI, kpi)
        XCTAssertEqual(finished.acquisitionLoadSummary, load)
    }

    /// `save(_:)` がインメモリ `false` による上書きを防ぎ、既存 DB 不整合と `.removed` 状態を正しく扱います。
    ///
    /// 責務: 距離・車両更新保存時の論理和保全、Raw からの自動補正、`.removed` 時の無誤爆を確認します。
    func testSavePreservesAndCorrectsExtendedFlagWhileRespectingRemovedState() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let activeID = ConnectionSessionID()
        try fixtures.repository.save(ConnectionSession(id: activeID, accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 10)))
        try Self.insertRawRow(sessionID: activeID, service: 0x22, pid: 0x1029, header: 0x7B0, in: fixtures.queue)
        try fixtures.updateSessionRow([Column("requiresExtendedPIDFormat").set(to: false)], id: activeID)

        var inMemoryUpdate = ConnectionSession(id: activeID, accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 10))
        inMemoryUpdate.observedVIN = "JF1ZD8TEST0000001"
        inMemoryUpdate.requiresExtendedPIDFormat = false
        try fixtures.repository.save(inMemoryUpdate)
        XCTAssertTrue(try fixtures.storedRecord(activeID).requiresExtendedPIDFormat)

        var removedTrue = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        removedTrue.rawLogSummary.localState = .removed
        removedTrue.requiresExtendedPIDFormat = true
        try fixtures.repository.save(removedTrue)
        var removedOverwrite = removedTrue
        removedOverwrite.requiresExtendedPIDFormat = false
        try fixtures.repository.save(removedOverwrite)
        XCTAssertTrue(try fixtures.storedRecord(removedTrue.id).requiresExtendedPIDFormat)

        var removedFalse = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        removedFalse.rawLogSummary.localState = .removed
        removedFalse.requiresExtendedPIDFormat = false
        try fixtures.repository.save(removedFalse)
        XCTAssertFalse(try fixtures.storedRecord(removedFalse.id).requiresExtendedPIDFormat)
    }

    /// `saveUserInitiatedStopReview` が子 Raw ログを確認して `requiresExtendedPIDFormat` を補正します。
    ///
    /// 責務: 過去バグで `0` 保存された停止確認対象セッションがユーザー確認時に `true` へ修復されることを確認します。
    func testSaveUserInitiatedStopReviewCorrectsExtendedFlagAndRejectsInvalidState() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 130)
        session.endReason = .vehicleNoResponse
        try fixtures.repository.save(session)
        try Self.insertRawRow(sessionID: session.id, service: 0x01, pid: 0x0C, header: 0x7E0, in: fixtures.queue)
        try fixtures.updateSessionRow([Column("requiresExtendedPIDFormat").set(to: false)], id: session.id)

        let reviewed = try fixtures.repository.saveUserInitiatedStopReview(session)
        let record = try fixtures.storedRecord(session.id)
        XCTAssertTrue(reviewed.requiresExtendedPIDFormat)
        XCTAssertEqual(reviewed.stopReviewDecision, .userInitiated)
        XCTAssertTrue(record.requiresExtendedPIDFormat)
        XCTAssertTrue(record.metadataPendingPublish)

        let unfinished = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 200))
        try fixtures.repository.save(unfinished)
        assertThrowsError(ConnectionSessionRepositoryError.invalidState) {
            _ = try fixtures.repository.saveUserInitiatedStopReview(unfinished)
        }
    }

    /// `sessions(for:)` 読込時に子テーブルの実レコードから `requiresExtendedPIDFormat` を安全補正します。
    ///
    /// 責務: DB 上 `0` の `pending` セッションを `service = 0x22`・`pid > 255`・`header != nil` の各条件で読込時補正し、
    /// 標準のみ・`.removed` は誤補正しないことを確認します。
    func testSessionsReadbackCorrectsExtendedFlagOnlyWhenExtendedRawExists() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let service22Session = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        let highPIDSession = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        let headerSession = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        let stdSession = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        var removedTrue = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        removedTrue.rawLogSummary.localState = .removed
        removedTrue.requiresExtendedPIDFormat = true

        for session in [service22Session, highPIDSession, headerSession, stdSession, removedTrue] {
            try fixtures.repository.save(session)
        }
        try Self.insertRawRow(sessionID: service22Session.id, service: 0x22, pid: 0x10, header: nil, in: fixtures.queue)
        try Self.insertRawRow(sessionID: highPIDSession.id, service: 0x01, pid: 256, header: nil, in: fixtures.queue)
        try Self.insertRawRow(sessionID: headerSession.id, service: 0x01, pid: 0x0C, header: 0x7E0, in: fixtures.queue)
        try Self.insertRawRow(sessionID: stdSession.id, service: 0x01, pid: 255, header: nil, in: fixtures.queue)
        for id in [service22Session.id, highPIDSession.id, headerSession.id] {
            try fixtures.updateSessionRow(
                [Column("requiresExtendedPIDFormat").set(to: false), Column("cloudSyncState").set(to: "pending")],
                id: id
            )
        }

        let loaded = try fixtures.repository.sessions(for: "account")
        XCTAssertEqual(loaded.first(where: { $0.id == service22Session.id })?.requiresExtendedPIDFormat, true)
        XCTAssertEqual(loaded.first(where: { $0.id == highPIDSession.id })?.requiresExtendedPIDFormat, true)
        XCTAssertEqual(loaded.first(where: { $0.id == headerSession.id })?.requiresExtendedPIDFormat, true)
        XCTAssertEqual(loaded.first(where: { $0.id == stdSession.id })?.requiresExtendedPIDFormat, false)
        XCTAssertEqual(loaded.first(where: { $0.id == removedTrue.id })?.requiresExtendedPIDFormat, true)
    }

    /// `markCloudUploaded` と `removeLocalEntries` が物理削除前に `requiresExtendedPIDFormat = true` を永続確定します。
    ///
    /// 責務: 単一トランザクションでアップロード済みにしつつ拡張フラグを確定し、Raw 削除後も `true` が維持されることを確認します。
    func testMarkCloudUploadedAndRemoveLocalEntriesPersistExtendedFlagBeforeDeletingRaw() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let extSession = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        let stdSession = GRDBConnectionSessionRepositoryFixtures.endedSession(account: "account")
        try fixtures.repository.save(extSession)
        try fixtures.repository.save(stdSession)

        try Self.insertRawRow(sessionID: extSession.id, service: 0x01, pid: 256, header: nil, in: fixtures.queue)
        try Self.insertRawRow(sessionID: stdSession.id, service: 0x01, pid: 12, header: nil, in: fixtures.queue)
        try fixtures.updateSessionRow(
            [
                Column("requiresExtendedPIDFormat").set(to: false),
                Column("localRawState").set(to: "available"),
                Column("metadataPendingPublish").set(to: true),
            ],
            id: extSession.id
        )
        try fixtures.updateSessionRow([Column("localRawState").set(to: "available")], id: stdSession.id)

        try fixtures.repository.markCloudUploaded(sessionID: extSession.id, manifestDigest: "digest-ext")
        let afterUpload = try fixtures.storedRecord(extSession.id)
        XCTAssertTrue(afterUpload.requiresExtendedPIDFormat)
        XCTAssertTrue(afterUpload.metadataPendingPublish)
        XCTAssertEqual(afterUpload.cloudSyncState, "uploaded")

        try fixtures.updateSessionRow([Column("requiresExtendedPIDFormat").set(to: false)], id: extSession.id)
        try fixtures.repository.removeLocalEntries(for: extSession.id)
        try fixtures.repository.removeLocalEntries(for: stdSession.id)

        let afterRemoval = try fixtures.storedRecord(extSession.id)
        XCTAssertTrue(afterRemoval.requiresExtendedPIDFormat)
        XCTAssertTrue(afterRemoval.metadataPendingPublish)
        XCTAssertEqual(afterRemoval.localRawState, "removed")
        XCTAssertEqual(try fixtures.repository.entryCount(for: extSession.id), 0)
        XCTAssertEqual(
            try fixtures.repository.sessions(for: "account").first(where: { $0.id == extSession.id })?.requiresExtendedPIDFormat,
            true
        )
        XCTAssertFalse(try fixtures.storedRecord(stdSession.id).requiresExtendedPIDFormat)
    }

    /// 中断回復（アカウント一括・単一セッション）でも子 Raw ログから `requiresExtendedPIDFormat` を確定します。
    ///
    /// 責務: `recoverInterruptedSessionAcquisitions` と `finishInterruptedSessionAcquisition` が `true` を失わないことを確認します。
    func testInterruptedRecoveryDeterminesExtendedFlagFromStoredRawLogs() throws {
        let fixtures = try GRDBConnectionSessionRepositoryFixtures()
        let acquisition = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: fixtures.queue)
        let s1 = ConnectionSession(accountIdentifier: "acc-1", startedAt: Date(timeIntervalSince1970: 100))
        let s2 = ConnectionSession(accountIdentifier: "acc-2", startedAt: Date(timeIntervalSince1970: 200))
        try fixtures.repository.save(s1)
        try fixtures.repository.save(s2)
        try Self.insertRawRow(sessionID: s1.id, service: 0x22, pid: 0x10, header: nil, in: fixtures.queue)
        try Self.insertRawRow(sessionID: s2.id, service: 0x01, pid: 0x0C, header: 0x7E0, in: fixtures.queue)
        try fixtures.updateSessionRow([Column("requiresExtendedPIDFormat").set(to: false)], id: s1.id)
        try fixtures.updateSessionRow([Column("requiresExtendedPIDFormat").set(to: false)], id: s2.id)

        let recovered = try acquisition.recoverInterruptedSessionAcquisitions(
            for: "acc-1", recoveredAt: Date(timeIntervalSince1970: 300)
        )
        XCTAssertEqual(recovered.map(\.requiresExtendedPIDFormat), [true])
        XCTAssertTrue(try fixtures.storedRecord(s1.id).requiresExtendedPIDFormat)

        let finished = try acquisition.finishInterruptedSessionAcquisition(
            s2, endedAt: Date(timeIntervalSince1970: 350)
        )
        XCTAssertTrue(finished.requiresExtendedPIDFormat)
        XCTAssertTrue(try fixtures.storedRecord(s2.id).requiresExtendedPIDFormat)
    }

    /// テスト用の `ConnectionSessionRawLogEntry` を生成します。
    ///
    /// 責務: 取得チャンク追記テスト向けの Raw エントリを組み立てます。
    private static func makeRaw(sequence: Int64, service: UInt8, pid: UInt16, header: UInt16? = nil) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: sequence,
            observedAt: Date(timeIntervalSince1970: 1_000 + Double(sequence)),
            batchElapsedNanoseconds: 100,
            service: service,
            pid: pid,
            header: header,
            payload: [0x01, 0x02],
            monotonicNanoseconds: 5_000 + UInt64(sequence),
            segmentOrdinal: 0
        )
    }

    /// Raw テーブルへ直接 1 行を挿入します。
    ///
    /// 責務: 過去バグ状態の再現用として指定サービス・PID・ヘッダーの Raw 行を書き込みます。
    private static func insertRawRow(
        sessionID: ConnectionSessionID,
        service: UInt8,
        pid: UInt16,
        header: UInt16?,
        in queue: DatabaseQueue
    ) throws {
        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO connection_session_raw_logs
                    (sessionID, sequence, observedAt, batchElapsedNanoseconds, service, pid, header, payload)
                    VALUES (?, 0, '2026-01-01 00:00:00.000', 100, ?, ?, ?, x'0102')
                    """,
                arguments: [
                    sessionID.rawValue.uuidString.lowercased(),
                    Int(service),
                    Int(pid),
                    header.map { Int($0) },
                ]
            )
        }
    }
}
