import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBConnectionSessionRepository` における `acquisitionLoadSummary` の保存・非破壊保持・異常値正規化を検証します。
@MainActor
final class GRDBConnectionSessionRepositoryLoadSummaryTests: XCTestCase {
    /// `save(_:)` が `acquisitionLoadSummary` の全フィールドを往復保持し、後続の `nil` 保存では既存値を保持することを検証します。
    ///
    /// 責務: 負荷要約の初回保存・非破壊保持（`incoming == nil`）・明示更新の一連の契約を確認します。
    func testSavePreservesExistingAcquisitionLoadSummaryWhenIncomingIsNilAndUpdatesWhenProvided() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let initialSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 210.5,
            completedBatchCount: 45,
            averageRoundDurationSeconds: 1.8,
            effectiveStandardHighRateHz: 0.75,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: initialSummary
        )
        try repository.save(session)

        let loadedInitial = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loadedInitial.acquisitionLoadSummary, initialSummary)

        // メタデータ更新等で acquisitionLoadSummary が nil のインスタンスで save しても既存要約が消えないこと
        session.endedAt = Date(timeIntervalSince1970: 320)
        session.endReason = .userDisconnected
        session.acquisitionLoadSummary = nil
        try repository.save(session)

        let loadedPreserved = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loadedPreserved.endReason, .userDisconnected)
        XCTAssertEqual(loadedPreserved.acquisitionLoadSummary, initialSummary)

        // 非 nil の新要約を渡した場合は更新されること
        let updatedSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 300.0,
            completedBatchCount: 150,
            averageRoundDurationSeconds: 1.2,
            effectiveStandardHighRateHz: 1.5,
            hasExtendedHeaderPID: false,
            activePIDCount: 12,
            highFrequencyPIDCount: 4,
            isRateDegradedOrHighLoad: false
        )
        session.acquisitionLoadSummary = updatedSummary
        try repository.save(session)

        let loadedUpdated = try XCTUnwrap(repository.sessions(for: "account").first)
        XCTAssertEqual(loadedUpdated.acquisitionLoadSummary, updatedSummary)
    }

    /// 負値や非有限数を含む `acquisitionLoadSummary` を保存しても SQLite CHECK 制約で失敗せず非負正規化されることを検証します。
    ///
    /// 責務: `GRDBConnectionSessionRepository.save(_:)` 経由でも書込前正規化により DB 障害を起こさないことを確認します。
    func testSaveNormalizesNegativeAndNonFiniteLoadSummaryWithoutSQLiteFailure() throws {
        let repository = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            acquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary(
                validElapsedSeconds: 200.0,
                completedBatchCount: 50,
                averageRoundDurationSeconds: -1.5,
                effectiveStandardHighRateHz: .nan,
                hasExtendedHeaderPID: false,
                activePIDCount: 10,
                highFrequencyPIDCount: 3,
                isRateDegradedOrHighLoad: false
            )
        )
        try repository.save(session)

        let loadedPartial = try XCTUnwrap(repository.sessions(for: "account").first?.acquisitionLoadSummary)
        XCTAssertNil(loadedPartial.averageRoundDurationSeconds)
        XCTAssertNil(loadedPartial.effectiveStandardHighRateHz)
        XCTAssertEqual(loadedPartial.validElapsedSeconds, 200.0)

        // 必須列が負値の場合は DB 保存成功しつつ復号は nil になること
        var secondSession = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 200),
            acquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary(
                validElapsedSeconds: -5.0,
                completedBatchCount: -1,
                averageRoundDurationSeconds: .infinity,
                effectiveStandardHighRateHz: -0.2,
                hasExtendedHeaderPID: true,
                activePIDCount: -3,
                highFrequencyPIDCount: -1,
                isRateDegradedOrHighLoad: true
            )
        )
        secondSession.endedAt = Date(timeIntervalSince1970: 300)
        secondSession.endReason = .userDisconnected
        try repository.save(secondSession)

        let loadedInvalid = try XCTUnwrap(repository.sessions(for: "account").first { $0.id == secondSession.id })
        XCTAssertNil(loadedInvalid.acquisitionLoadSummary)
    }

    /// `saveAcquisitionLoadSummary` が `metadataPendingPublish` を立てず、既存 `drivingKPI` と `stopReviewDecision` を保持することを検証します。
    ///
    /// 責務: 終了済み・未集計・所有者一致セッションへの原子的更新が CloudKit 再公開フラグや他メタデータを汚染しないことを確認します。
    func testSaveAcquisitionLoadSummaryDoesNotSetMetadataPendingPublishAndPreservesKPIAndStopReview() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let kpi = ConnectionSessionDrivingKPI(maxRPM: 7_100, computedAt: Date(timeIntervalSince1970: 500))
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 100),
            drivingKPI: kpi
        )
        session.endedAt = Date(timeIntervalSince1970: 320)
        session.endReason = .connectionLost
        session.stopReviewDecision = .userInitiated
        try fixture.repository.save(session)
        XCTAssertFalse(try fixture.storedRecord(session.id).metadataPendingPublish)

        let summary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 220.0,
            completedBatchCount: 44,
            averageRoundDurationSeconds: 1.8,
            effectiveStandardHighRateHz: 0.75,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        let updated = try XCTUnwrap(
            fixture.repository.saveAcquisitionLoadSummary(summary, for: session.id, accountIdentifier: "account")
        )
        XCTAssertEqual(updated.acquisitionLoadSummary, summary)
        XCTAssertEqual(updated.drivingKPI, kpi)
        XCTAssertEqual(updated.stopReviewDecision, .userInitiated)
        XCTAssertFalse(try fixture.storedRecord(session.id).metadataPendingPublish)
        XCTAssertFalse(try fixture.repository.pendingMetadataPublishSessionIDs(for: "account").contains(session.id))
    }

    /// `saveAcquisitionLoadSummary` が未終了・所有者不一致・不在・既存負荷要約あり時に上書きせず `nil` を返すことを検証します。
    ///
    /// 責務: 4条件の原子的 `UPDATE` ガードにより、不正状態や既存値の破壊が起きないことを確認します。
    func testSaveAcquisitionLoadSummaryGuardsUnendedForeignMissingAndAlreadySaved() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let unended = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 10))
        let ended = try fixture.seedEndedSession(rawCount: 1, account: "account")
        try fixture.repository.save(unended)

        let firstSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 190.0,
            completedBatchCount: 20,
            averageRoundDurationSeconds: 1.9,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 25,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        let secondSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 300.0,
            completedBatchCount: 300,
            averageRoundDurationSeconds: 1.0,
            effectiveStandardHighRateHz: 1.0,
            hasExtendedHeaderPID: false,
            activePIDCount: 5,
            highFrequencyPIDCount: 4,
            isRateDegradedOrHighLoad: false
        )

        XCTAssertNil(try fixture.repository.saveAcquisitionLoadSummary(firstSummary, for: unended.id, accountIdentifier: "account"))
        XCTAssertNil(try fixture.repository.saveAcquisitionLoadSummary(firstSummary, for: ended.id, accountIdentifier: "other-account"))
        XCTAssertNil(try fixture.repository.saveAcquisitionLoadSummary(firstSummary, for: ConnectionSessionID(), accountIdentifier: "account"))

        let saved = try XCTUnwrap(
            fixture.repository.saveAcquisitionLoadSummary(firstSummary, for: ended.id, accountIdentifier: "account")
        )
        XCTAssertEqual(saved.acquisitionLoadSummary, firstSummary)

        // 既集計済みセッションへの上書きは拒否される
        XCTAssertNil(try fixture.repository.saveAcquisitionLoadSummary(secondSummary, for: ended.id, accountIdentifier: "account"))
        XCTAssertEqual(
            try fixture.repository.sessions(for: "account").first { $0.id == ended.id }?.acquisitionLoadSummary,
            firstSummary
        )
    }

    /// `isEstimatedFromRawLogs` の保存・復元（`NULL`→`false` 含む）と `metadataPendingPublish` 非変更を検証します。
    ///
    /// 責務: `save(_:)` と `saveAcquisitionLoadSummary` の双方が `isEstimatedFromRawLogs` を往復保持し、再公開フラグを立てないことを確認します。
    func testSaveAndRestoreEstimatedFromRawLogsFlagWithoutSettingMetadataPendingPublish() throws {
        let fixture = try GRDBConnectionSessionRepositoryFixtures()
        let session = try fixture.seedEndedSession(rawCount: 2, account: "account")
        let estimated = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 200.0,
            completedBatchCount: 40,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true,
            isEstimatedFromRawLogs: true
        )

        let saved = try XCTUnwrap(
            fixture.repository.saveAcquisitionLoadSummary(estimated, for: session.id, accountIdentifier: "account")
        )
        XCTAssertEqual(saved.acquisitionLoadSummary, estimated)
        XCTAssertTrue(try XCTUnwrap(saved.acquisitionLoadSummary).isEstimatedFromRawLogs)
        XCTAssertEqual(try fixture.storedRecord(session.id).acquisitionLoadIsEstimatedFromRawLogs, true)
        XCTAssertFalse(try fixture.storedRecord(session.id).metadataPendingPublish)
        XCTAssertEqual(
            try fixture.repository.sessions(for: "account").first { $0.id == session.id }?.acquisitionLoadSummary,
            estimated
        )

        // incoming == nil の save(_:) でも isEstimatedFromRawLogs == true を保持し続ける
        var updatedSession = saved
        updatedSession.acquisitionLoadSummary = nil
        updatedSession.stopReviewDecision = .userInitiated
        try fixture.repository.save(updatedSession)
        let afterSave = try XCTUnwrap(
            fixture.repository.sessions(for: "account").first { $0.id == session.id }
        )
        XCTAssertEqual(afterSave.acquisitionLoadSummary, estimated)

        // DB列が NULL の旧データ相当でも false として復元される
        try fixture.updateSessionRow(
            [Column("acquisitionLoadIsEstimatedFromRawLogs").set(to: nil)],
            id: session.id
        )
        let restoredWithNullFlag = try XCTUnwrap(
            fixture.repository.sessions(for: "account").first { $0.id == session.id }?.acquisitionLoadSummary
        )
        XCTAssertFalse(restoredWithNullFlag.isEstimatedFromRawLogs)
    }
}
