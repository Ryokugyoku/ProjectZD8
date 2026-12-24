import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionLoadSummaryComposition` と `ConnectionSessionLifecycleModel` / `ConnectionHistoryModel` 連携を検証します。
@MainActor
final class ConnectionSessionLoadSummaryCompositionTests: XCTestCase {
    /// ライフサイクル終了後にバックグラウンド集計が走り、GRDB 保存と `ConnectionHistoryModel` への部分反映が完了することを検証します。
    ///
    /// 責務: `makeFlow` で組み立てたフローが終了通知を受けてローカル負荷要約を算出・永続化し、履歴一覧へ反映することを確認します。
    func testMakeFlowConnectsLifecycleEndToGRDBPersistenceAndHistoryUpdate() async throws {
        let queue = try DatabaseQueue()
        let storage = ConnectionSessionStorageDependencies.makeProduction(openDatabaseQueue: { queue })
        let definitionRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let history = ConnectionHistoryModel(repository: storage.sessions)
        let flow = ConnectionSessionLoadSummaryComposition.makeFlow(
            storage: storage,
            definitionRepository: definitionRepo,
            history: history
        )

        var currentTime = Date(timeIntervalSince1970: 1_000)
        let lifecycle = ConnectionSessionLifecycleModel(
            repository: storage.sessions,
            acquisitionTerminationRepository: storage.acquisition,
            now: { currentTime },
            historyDidChange: { history.send(.localDataChanged) },
            loadSummaryFlow: flow
        )

        lifecycle.send(.accountIdentifierChanged("account"))
        history.send(.accountIdentifierChanged("account"))
        lifecycle.send(.startRequested)
        let session = try XCTUnwrap(lifecycle.activeSession)

        // マニフェストと完了バッチ1件を実 GRDB へ記録
        let snapshot = try AcquisitionPIDDefinitionSnapshot(
            request: OBDPIDRequest(service: 0x01, pid: 0x0C),
            capabilitySupport: .supported,
            isCollectionEnabled: true,
            definitionRevision: 1,
            requiredByteCount: 2,
            definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 1, expression: "(A * 256 + B) / 4"),
            unit: "rpm",
            validityRange: try .inclusive(minimum: 0, maximum: 16_383.75)
        )
        let manifest = try ConnectionSessionAcquisitionManifest(
            manifestVersion: 1,
            applicationVersion: AcquisitionApplicationVersion(marketingVersion: "1.0", buildVersion: "1"),
            schemaContractVersion: 1,
            pollingPolicyVersion: 1,
            orderedRequestedPIDs: OrderedAcquisitionPIDSet(requests: [snapshot.request]),
            pidDefinitions: [snapshot],
            acquisitionPlatform: .macOS,
            modelInputManifestVersion: 1
        )
        try storage.acquisition.saveStartOnce(manifest: manifest, startedAt: Date(timeIntervalSince1970: 1_001), for: session.id)
        try recordCompletedBatch(
            ordinal: 0,
            startedAt: Date(timeIntervalSince1970: 1_002),
            completedAt: Date(timeIntervalSince1970: 1_004),
            sessionID: session.id,
            storage: storage
        )

        currentTime = Date(timeIntervalSince1970: 1_010)
        lifecycle.send(.endRequested(.userDisconnected))
        await lifecycle.waitUntilDrivingKPIComputationsIdle()

        let persisted = try XCTUnwrap(try storage.sessions.sessions(for: "account").first { $0.id == session.id })
        let summary = try XCTUnwrap(persisted.acquisitionLoadSummary)
        XCTAssertEqual(summary.completedBatchCount, 1)
        XCTAssertEqual(summary.validElapsedSeconds, 2.0, accuracy: 1e-6)
        XCTAssertEqual(summary.highFrequencyPIDCount, 1)

        let historyItem = try XCTUnwrap(history.state.sessions.first { $0.id == session.id })
        XCTAssertEqual(historyItem.acquisitionLoadSummary, summary)
        XCTAssertEqual(history.state.phase, .loaded)
    }

    /// アカウント切替時に `cancelPendingDrivingKPIComputations` 経由で `loadSummaryFlow?.cancelAll()` が動作することを検証します。
    ///
    /// 責務: ライフサイクルのキャンセル連動がエラーなく完了し、サインアウト状態では保存が行われないことを確認します。
    func testAccountSwitchCancelsLoadSummaryFlowWithoutError() async throws {
        let queue = try DatabaseQueue()
        let storage = ConnectionSessionStorageDependencies.makeProduction(openDatabaseQueue: { queue })
        let definitionRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let history = ConnectionHistoryModel(repository: storage.sessions)
        let flow = ConnectionSessionLoadSummaryComposition.makeFlow(
            storage: storage,
            definitionRepository: definitionRepo,
            history: history
        )
        let lifecycle = ConnectionSessionLifecycleModel(
            repository: storage.sessions,
            acquisitionTerminationRepository: storage.acquisition,
            now: { Date(timeIntervalSince1970: 1_000) },
            loadSummaryFlow: flow
        )

        lifecycle.send(.accountIdentifierChanged("account-a"))
        lifecycle.send(.startRequested)
        lifecycle.send(.accountIdentifierChanged(nil))
        await lifecycle.waitUntilDrivingKPIComputationsIdle()

        XCTAssertTrue(history.state.sessions.isEmpty)
    }

    private func recordCompletedBatch(
        ordinal: Int64,
        startedAt: Date,
        completedAt: Date,
        sessionID: ConnectionSessionID,
        storage: ConnectionSessionStorageDependencies
    ) throws {
        let identity = try AcquisitionBatchIdentity(ordinal: ordinal)
        let selected = try PIDRequestEvidence(
            requestOrdinal: 0,
            manifestPIDOrdinal: 0,
            dispatchState: .selectedOnly,
            transportOutcome: nil,
            valueOutcome: .notEvaluated,
            rawSequence: nil,
            elapsedNanoseconds: nil,
            reasonCode: nil
        )
        let initialBatch = try AcquisitionBatchEvidence(
            identity: identity,
            generation: 1,
            policyTick: UInt(ordinal),
            isSelectionEvaluationComplete: true,
            startedAt: startedAt,
            completionState: nil,
            completedAt: nil,
            failure: nil,
            requests: [selected]
        )
        try storage.acquisition.beginBatch(initialBatch, for: sessionID)
        try storage.acquisition.markRequestDispatchBegun(requestOrdinal: 0, in: identity, for: sessionID)
        let terminalReq = try storage.acquisition.saveNonRespondedRequest(
            outcome: .timedOut,
            elapsedNanoseconds: 2_000_000_000,
            reasonCode: nil,
            requestOrdinal: 0,
            in: identity,
            for: sessionID
        )
        let completedBatch = try AcquisitionBatchEvidence(
            identity: identity,
            generation: 1,
            policyTick: UInt(ordinal),
            isSelectionEvaluationComplete: true,
            startedAt: startedAt,
            completionState: .completed,
            completedAt: completedAt,
            failure: nil,
            requests: [terminalReq]
        )
        try storage.acquisition.finishBatch(completedBatch, for: sessionID)
    }
}
