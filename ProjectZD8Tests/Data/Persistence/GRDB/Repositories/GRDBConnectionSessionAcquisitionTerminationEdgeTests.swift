import Foundation
import GRDB
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `GRDBConnectionSessionAcquisitionRepository+Termination` の境界条件・エラー変換を検証します。
@MainActor
final class GRDBConnectionSessionAcquisitionTerminationEdgeTests: XCTestCase {
    /// `sealInterruptedBatches` はopen batchのみをterminatedUnknownへ閉じ、親sessionは未終了で残します。
    ///
    /// 責務: 猶予内回復でdispatchBegun要求がunknownAfterTerminationへ確定しsessionが維持されることを確認します。
    func testSealInterruptedBatchesClosesOnlyOpenBatches() throws {
        let fixture = try makeFixture(startManifest: true, beginBatch: true)
        let completedAt = Date(timeIntervalSince1970: 12)

        try fixture.acquisition.sealInterruptedBatches(for: fixture.session.id, completedAt: completedAt)

        let batch = try XCTUnwrap(fixture.acquisition.batches(for: fixture.session.id).first)
        XCTAssertEqual(batch.completionState, .terminatedUnknown)
        XCTAssertEqual(batch.failure, .processTerminated)
        XCTAssertEqual(batch.completedAt, completedAt)
        XCTAssertEqual(batch.requests[0].transportOutcome, .unknownAfterTermination)
        XCTAssertEqual(batch.requests[0].reasonCode, "process_terminated_after_dispatch")
        XCTAssertNil(try fixture.storage.sessions(for: fixture.session.accountIdentifier).first?.endedAt)
    }

    /// `finishInterruptedSessionAcquisition` は1件のsession・open batch・境界を原子的に異常終了へ閉じます。
    ///
    /// 責務: 1件単位の中断終了経路が全証跡をunexpectedTerminationで確定することを確認します。
    func testFinishInterruptedSessionAcquisitionClosesSingleSession() throws {
        let fixture = try makeFixture(startManifest: true, beginBatch: true)
        let endedAt = Date(timeIntervalSince1970: 15)

        let ended = try fixture.acquisition.finishInterruptedSessionAcquisition(
            fixture.session,
            endedAt: endedAt
        )

        XCTAssertEqual(ended.endedAt, endedAt)
        XCTAssertEqual(ended.endReason, .unexpectedTermination)
        let batch = try XCTUnwrap(fixture.acquisition.batches(for: fixture.session.id).first)
        XCTAssertEqual(batch.completionState, .terminatedUnknown)
        XCTAssertEqual(
            try fixture.acquisition.boundaryEvidence(for: fixture.session.id),
            [.started(at: Date(timeIntervalSince1970: 2)), .ended(at: endedAt, reason: .unexpectedTermination)]
        )
    }

    /// 既終了または不在のsessionに対する終了要求は `.conflict` を返します。
    ///
    /// 責務: `finishSessionRecord` の前提違反が黙って上書きされないことを確認します。
    func testFinishAlreadyEndedOrMissingSessionThrowsConflict() throws {
        let fixture = try makeFixture(startManifest: true, beginBatch: false)
        _ = try fixture.acquisition.finishSessionAcquisition(
            fixture.session,
            endedAt: Date(timeIntervalSince1970: 10),
            reason: .userDisconnected
        )

        XCTAssertThrowsError(
            try fixture.acquisition.finishSessionAcquisition(
                fixture.session,
                endedAt: Date(timeIntervalSince1970: 11),
                reason: .userDisconnected
            )
        ) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .conflict)
        }

        let missingSession = ConnectionSession(
            id: ConnectionSessionID(rawValue: UUID()),
            accountIdentifier: fixture.session.accountIdentifier,
            startedAt: Date(timeIntervalSince1970: 1)
        )
        XCTAssertThrowsError(
            try fixture.acquisition.finishInterruptedSessionAcquisition(
                missingSession,
                endedAt: Date(timeIntervalSince1970: 12)
            )
        ) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .conflict)
        }
    }

    /// manifest未開始のsession終了では終了境界を作らずsessionだけを閉じます。
    ///
    /// 責務: `appendEndIfAcquisitionStarted` の境界空ケースが安全にスキップされることを確認します。
    func testFinishSessionWithoutManifestLeavesBoundariesEmpty() throws {
        let fixture = try makeFixture(startManifest: false, beginBatch: false)
        let endedAt = Date(timeIntervalSince1970: 8)

        let ended = try fixture.acquisition.finishSessionAcquisition(
            fixture.session,
            endedAt: endedAt,
            reason: .userDisconnected
        )

        XCTAssertEqual(ended.endedAt, endedAt)
        XCTAssertTrue(try fixture.acquisition.boundaryEvidence(for: fixture.session.id).isEmpty)
    }

    /// 既存ended境界と同一なら冪等完了、不一致なら `.conflict`、開始前時刻なら `.endBeforeStart` を返します。
    ///
    /// 責務: `appendEndIfAcquisitionStarted` の既存ended分岐・時系列違反分岐を網羅します。
    func testAppendEndBoundaryIdempotencyConflictAndEndBeforeStart() throws {
        let sameFixture = try makeFixture(startManifest: true, beginBatch: false)
        let endedAt = Date(timeIntervalSince1970: 10)
        try sameFixture.acquisition.appendEnd(at: endedAt, reason: .connectionLost, for: sameFixture.session.id)
        let ended = try sameFixture.acquisition.finishSessionAcquisition(
            sameFixture.session,
            endedAt: endedAt,
            reason: .connectionLost
        )
        XCTAssertEqual(ended.endReason, .connectionLost)

        let conflictFixture = try makeFixture(startManifest: true, beginBatch: false)
        try conflictFixture.acquisition.appendEnd(at: endedAt, reason: .connectionLost, for: conflictFixture.session.id)
        XCTAssertThrowsError(
            try conflictFixture.acquisition.finishSessionAcquisition(
                conflictFixture.session,
                endedAt: Date(timeIntervalSince1970: 11),
                reason: .connectionLost
            )
        ) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .conflict)
        }

        let earlyFixture = try makeFixture(startManifest: true, beginBatch: false)
        XCTAssertThrowsError(
            try earlyFixture.acquisition.finishSessionAcquisition(
                earlyFixture.session,
                endedAt: Date(timeIntervalSince1970: 1),
                reason: .userDisconnected
            )
        ) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .endBeforeStart)
        }
    }

    /// DB書込失敗時の `sealInterruptedBatches` / `finishInterruptedSessionAcquisition` / `recoverInterruptedSessionAcquisitions` は `.unavailable` を返します。
    ///
    /// 責務: 予期しないSQLiteエラーが各公開APIのcatch節で `.unavailable` へ統一変換されることを確認します。
    func testUnexpectedDatabaseErrorsMapToUnavailable() throws {
        let sealFixture = try makeFixture(startManifest: true, beginBatch: true)
        try installBatchSealFailureTrigger(on: sealFixture.queue)
        XCTAssertThrowsError(
            try sealFixture.acquisition.sealInterruptedBatches(
                for: sealFixture.session.id,
                completedAt: Date(timeIntervalSince1970: 12)
            )
        ) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .unavailable)
        }

        let finishFixture = try makeFixture(startManifest: true, beginBatch: true)
        try installBatchSealFailureTrigger(on: finishFixture.queue)
        XCTAssertThrowsError(
            try finishFixture.acquisition.finishInterruptedSessionAcquisition(
                finishFixture.session,
                endedAt: Date(timeIntervalSince1970: 12)
            )
        ) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .unavailable)
        }

        let recoverFixture = try makeFixture(startManifest: true, beginBatch: true)
        try installBatchSealFailureTrigger(on: recoverFixture.queue)
        XCTAssertThrowsError(
            try recoverFixture.acquisition.recoverInterruptedSessionAcquisitions(
                for: recoverFixture.session.accountIdentifier,
                recoveredAt: Date(timeIntervalSince1970: 12)
            )
        ) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .unavailable)
        }
    }

    /// batch seal更新を常に失敗させるSQLiteトリガーを設置します。
    ///
    /// 責務: 回復・終了トランザクションの予期しないSQLite失敗を再現します。
    private func installBatchSealFailureTrigger(on queue: DatabaseQueue) throws {
        try queue.write { database in
            try database.execute(sql: """
                CREATE TRIGGER test_fail_batch_seal
                BEFORE UPDATE OF isSealed ON connection_session_acquisition_batches
                BEGIN
                    SELECT RAISE(ABORT, 'injected batch seal failure');
                END
                """)
        }
    }

    /// in-memory DB上にテスト用session・任意のmanifest・open batchを作成します。
    ///
    /// 責務: 各境界ケースに必要な最小限の親子レコードを準備します。
    private func makeFixture(
        startManifest: Bool,
        beginBatch: Bool
    ) throws -> TerminationEdgeFixture {
        let queue = try DatabaseQueue()
        let storage = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let acquisition = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: queue)
        let session = ConnectionSession(
            id: ConnectionSessionID(rawValue: UUID()),
            accountIdentifier: "termination-edge-\(UUID().uuidString)",
            startedAt: Date(timeIntervalSince1970: 1)
        )
        try storage.save(session)
        if startManifest {
            let request = OBDPIDRequest(service: 1, pid: 12)
            let manifest = try ConnectionSessionAcquisitionManifest(
                manifestVersion: 1,
                applicationVersion: AcquisitionApplicationVersion(marketingVersion: "1", buildVersion: "1"),
                schemaContractVersion: 1,
                pollingPolicyVersion: 1,
                orderedRequestedPIDs: OrderedAcquisitionPIDSet(requests: [request]),
                pidDefinitions: [
                    AcquisitionPIDDefinitionSnapshot(
                        request: request,
                        capabilitySupport: .supported,
                        isCollectionEnabled: true,
                        definitionRevision: 1,
                        requiredByteCount: 1,
                        definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 1, expression: "A"),
                        unit: "unit",
                        validityRange: try .inclusive(minimum: 0, maximum: 255)
                    )
                ],
                acquisitionPlatform: .macOS,
                modelInputManifestVersion: 1
            )
            try acquisition.saveStartOnce(manifest: manifest, startedAt: Date(timeIntervalSince1970: 2), for: session.id)
        }
        if beginBatch {
            let identity = try AcquisitionBatchIdentity(ordinal: 0)
            let open = try AcquisitionBatchEvidence(
                identity: identity,
                generation: 1,
                policyTick: 0,
                isSelectionEvaluationComplete: true,
                startedAt: Date(timeIntervalSince1970: 3),
                completionState: nil,
                completedAt: nil,
                failure: nil,
                requests: [
                    try PIDRequestEvidence(
                        requestOrdinal: 0,
                        manifestPIDOrdinal: 0,
                        dispatchState: .selectedOnly,
                        transportOutcome: nil,
                        valueOutcome: .notEvaluated,
                        rawSequence: nil,
                        elapsedNanoseconds: nil,
                        reasonCode: nil
                    )
                ]
            )
            try acquisition.beginBatch(open, for: session.id)
            try acquisition.markRequestDispatchBegun(requestOrdinal: 0, in: identity, for: session.id)
        }
        return TerminationEdgeFixture(queue: queue, storage: storage, acquisition: acquisition, session: session)
    }
}

/// `GRDBConnectionSessionAcquisitionTerminationEdgeTests` 用fixtureです。
private struct TerminationEdgeFixture {
    /// トリガー注入用共有Queueです。
    let queue: DatabaseQueue
    /// 親session保存先です。
    let storage: GRDBConnectionSessionRepository
    /// 取得証拠保存先です。
    let acquisition: GRDBConnectionSessionAcquisitionRepository
    /// 対象sessionです。
    let session: ConnectionSession
}
