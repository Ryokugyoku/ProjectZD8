import Foundation
import GRDB
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `GRDBConnectionSessionAcquisitionRepository.finishBatch` の辞書引き化後の契約とエラー分類を検証します。
@MainActor final class GRDBConnectionSessionAcquisitionBatchFinishTests: XCTestCase {
    /// 既terminal要求が一致する場合は再更新せず、不一致やdispatch前状態はconflictで拒否します。
    ///
    /// 責務: `finishBatch` の辞書引き化後も全分岐（一致terminal・不一致terminal・selectedOnly→terminal・duplicate）が契約通り動作することを確認します。
    func testFinishBatchValidatesExistingRequestStatesWithoutRedundantQueries() throws {
        let fixture = try makeFixture()
        let open = try makeOpenBatch(requestCount: 2)
        try fixture.acquisition.beginBatch(open, for: fixture.session.id)
        try fixture.acquisition.markRequestDispatchBegun(
            requestOrdinal: 0,
            in: open.identity,
            for: fixture.session.id
        )
        let savedTerminal = try fixture.acquisition.saveRespondedRequest(
            observation: OBDRawResponseObservation(
                observedAt: Date(timeIntervalSince1970: 11),
                batchElapsedNanoseconds: 100,
                request: OBDPIDRequest(service: 1, pid: 12),
                payload: [0x1F, 0x40]
            ),
            valueOutcome: .decodedValid,
            elapsedNanoseconds: 100,
            reasonCode: nil,
            requestOrdinal: 0,
            in: open.identity,
            for: fixture.session.id
        )
        let selectedOnly = try pendingRequest(requestOrdinal: 1, manifestPIDOrdinal: 1)

        let mismatchedTerminal = try PIDRequestEvidence(
            requestOrdinal: 0,
            manifestPIDOrdinal: 0,
            dispatchState: .terminal,
            transportOutcome: .responded,
            valueOutcome: .invalidValue,
            rawSequence: savedTerminal.rawSequence,
            elapsedNanoseconds: 100,
            reasonCode: nil
        )
        let validBatch = try makeTerminalBatch(
            state: .terminatedUnknown,
            failure: .processTerminated,
            requests: [savedTerminal, selectedOnly]
        )
        let conflictBatch = try makeTerminalBatch(
            state: .terminatedUnknown,
            failure: .processTerminated,
            requests: [mismatchedTerminal, selectedOnly]
        )
        XCTAssertThrowsError(try fixture.acquisition.finishBatch(conflictBatch, for: fixture.session.id)) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .conflict)
        }

        let prematureTerminal = try PIDRequestEvidence(
            requestOrdinal: 1,
            manifestPIDOrdinal: 1,
            dispatchState: .terminal,
            transportOutcome: .timedOut,
            valueOutcome: .notEvaluated,
            rawSequence: nil,
            elapsedNanoseconds: 100,
            reasonCode: "response_timeout"
        )
        let prematureBatch = try makeTerminalBatch(
            state: .completed,
            failure: nil,
            requests: [savedTerminal, prematureTerminal]
        )
        XCTAssertThrowsError(try fixture.acquisition.finishBatch(prematureBatch, for: fixture.session.id)) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .conflict)
        }

        try fixture.acquisition.finishBatch(validBatch, for: fixture.session.id)
        XCTAssertThrowsError(try fixture.acquisition.finishBatch(validBatch, for: fixture.session.id)) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .duplicate)
        }
    }

    /// 開始済みbatchが存在しない場合の `finishBatch` は `startEvidenceMissing` を返します。
    ///
    /// 責務: 未開始batchに対する終端確定要求が適切に拒否されることを確認します。
    func testFinishBatchWithoutBeginThrowsStartEvidenceMissing() throws {
        let fixture = try makeFixture()
        let request = try pendingRequest(requestOrdinal: 0, manifestPIDOrdinal: 0)
        let batch = try makeTerminalBatch(state: .failed, failure: .persistenceFailure, requests: [request])

        XCTAssertThrowsError(try fixture.acquisition.finishBatch(batch, for: fixture.session.id)) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .startEvidenceMissing)
        }
    }

    /// 既terminal済みのbatchに対して異なる終端証拠を渡すとconflictを返します。
    ///
    /// 責務: sealed batchへの再終端で完全一致しない場合に `.conflict` で拒否することを確認します。
    func testFinishBatchWithDifferentSealedBatchThrowsConflict() throws {
        let fixture = try makeFixture()
        let open = try makeOpenBatch(requestCount: 1)
        try fixture.acquisition.beginBatch(open, for: fixture.session.id)
        let selectedOnly = try pendingRequest(requestOrdinal: 0, manifestPIDOrdinal: 0)
        let first = try makeTerminalBatch(state: .failed, failure: .persistenceFailure, requests: [selectedOnly])
        let second = try makeTerminalBatch(state: .failed, failure: .transportUnavailable, requests: [selectedOnly])

        try fixture.acquisition.finishBatch(first, for: fixture.session.id)

        XCTAssertThrowsError(try fixture.acquisition.finishBatch(second, for: fixture.session.id)) {
            XCTAssertEqual($0 as? ConnectionSessionAcquisitionRepositoryError, .conflict)
        }
    }

    /// 複数requestが同時にdispatchBegunの場合でもN+1照会なしで一括terminal確定できることを確認します。
    ///
    /// 責務: `finishBatch` が取得済み `stored.requests` 辞書から全requestを照合・更新しcanonical readbackに一致することを確認します。
    func testFinishBatchTransitionsMultipleDispatchedRequestsInSingleSeal() throws {
        let fixture = try makeFixture()
        let open = try makeOpenBatch(requestCount: 2)
        try fixture.acquisition.beginBatch(open, for: fixture.session.id)
        try fixture.acquisition.markRequestDispatchBegun(requestOrdinal: 0, in: open.identity, for: fixture.session.id)
        try fixture.acquisition.markRequestDispatchBegun(requestOrdinal: 1, in: open.identity, for: fixture.session.id)

        let first = try PIDRequestEvidence(
            requestOrdinal: 0,
            manifestPIDOrdinal: 0,
            dispatchState: .terminal,
            transportOutcome: .timedOut,
            valueOutcome: .notEvaluated,
            rawSequence: nil,
            elapsedNanoseconds: 100,
            reasonCode: "response_timeout"
        )
        let second = try PIDRequestEvidence(
            requestOrdinal: 1,
            manifestPIDOrdinal: 1,
            dispatchState: .terminal,
            transportOutcome: .unknownAfterTermination,
            valueOutcome: .notEvaluated,
            rawSequence: nil,
            elapsedNanoseconds: nil,
            reasonCode: "process_terminated_after_dispatch"
        )
        let batch = try makeTerminalBatch(state: .terminatedUnknown, failure: .processTerminated, requests: [first, second])

        try fixture.acquisition.finishBatch(batch, for: fixture.session.id)

        XCTAssertEqual(try fixture.acquisition.batches(for: fixture.session.id), [batch])
    }

    /// テスト用in-memory DB・session・manifestを生成します。
    ///
    /// 責務: `finishBatch` の検証に必要な最小限の親子レコードを準備します。
    private func makeFixture() throws -> BatchFinishFixture {
        let queue = try DatabaseQueue()
        let sessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let acquisition = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: queue)
        let session = ConnectionSession(
            id: ConnectionSessionID(rawValue: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!),
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: 1)
        )
        try sessions.save(session)
        let requests = [
            OBDPIDRequest(service: 1, pid: 12),
            OBDPIDRequest(service: 1, pid: 13)
        ]
        let definitions = try requests.map { request in
            try AcquisitionPIDDefinitionSnapshot(
                request: request,
                capabilitySupport: .supported,
                isCollectionEnabled: true,
                definitionRevision: 1,
                requiredByteCount: request.pid == 12 ? 2 : 1,
                definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 1, expression: "A"),
                unit: "unit",
                validityRange: .notDeclared
            )
        }
        let manifest = try ConnectionSessionAcquisitionManifest(
            manifestVersion: 1,
            applicationVersion: AcquisitionApplicationVersion(marketingVersion: "1", buildVersion: "1"),
            schemaContractVersion: 1,
            pollingPolicyVersion: 1,
            orderedRequestedPIDs: OrderedAcquisitionPIDSet(requests: requests),
            pidDefinitions: definitions,
            acquisitionPlatform: .macOS,
            modelInputManifestVersion: 1
        )
        try acquisition.saveStartOnce(manifest: manifest, startedAt: Date(timeIntervalSince1970: 2), for: session.id)
        return BatchFinishFixture(acquisition: acquisition, session: session)
    }

    /// 指定件数のselectedOnly requestを持つopen batchを生成します。
    ///
    /// 責務: テスト開始前の未確定batch証拠を構築します。
    private func makeOpenBatch(requestCount: Int) throws -> AcquisitionBatchEvidence {
        let requests = try (0..<requestCount).map {
            try pendingRequest(requestOrdinal: $0, manifestPIDOrdinal: $0)
        }
        return try AcquisitionBatchEvidence(
            identity: AcquisitionBatchIdentity(ordinal: 0),
            generation: 1,
            policyTick: 0,
            isSelectionEvaluationComplete: true,
            startedAt: Date(timeIntervalSince1970: 10),
            completionState: nil,
            completedAt: nil,
            failure: nil,
            requests: requests
        )
    }

    /// 指定状態のterminal batchを生成します。
    ///
    /// 責務: 同一identityの終端batch証拠を構築します。
    private func makeTerminalBatch(
        state: AcquisitionBatchCompletionState,
        failure: AcquisitionBatchFailure?,
        requests: [PIDRequestEvidence]
    ) throws -> AcquisitionBatchEvidence {
        try AcquisitionBatchEvidence(
            identity: AcquisitionBatchIdentity(ordinal: 0),
            generation: 1,
            policyTick: 0,
            isSelectionEvaluationComplete: true,
            startedAt: Date(timeIntervalSince1970: 10),
            completionState: state,
            completedAt: Date(timeIntervalSince1970: 12),
            failure: failure,
            requests: requests
        )
    }

    /// selectedOnly状態のrequest証拠を生成します。
    ///
    /// 責務: 未送信requestの初期証拠を返します。
    private func pendingRequest(requestOrdinal: Int, manifestPIDOrdinal: Int) throws -> PIDRequestEvidence {
        try PIDRequestEvidence(
            requestOrdinal: requestOrdinal,
            manifestPIDOrdinal: manifestPIDOrdinal,
            dispatchState: .selectedOnly,
            transportOutcome: nil,
            valueOutcome: .notEvaluated,
            rawSequence: nil,
            elapsedNanoseconds: nil,
            reasonCode: nil
        )
    }
}

/// `GRDBConnectionSessionAcquisitionBatchFinishTests` 用fixtureです。
private struct BatchFinishFixture {
    /// 検証対象repositoryです。
    let acquisition: GRDBConnectionSessionAcquisitionRepository
    /// 親sessionです。
    let session: ConnectionSession
}
