import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionLoadSummaryFlow` の非同期負荷集計・保存・キャンセル・フォールバック判定を検証します。
@MainActor
final class ConnectionSessionLoadSummaryFlowTests: XCTestCase {
    private var activeGate: LoadSummaryFlowGate?

    override func tearDown() async throws {
        activeGate?.releaseAll()
        activeGate = nil
        try await super.tearDown()
    }

    /// 終了セッションのマニフェストと完了バッチから負荷要約を算出・保存し、`onSummaryComputed` を呼ぶことを検証します。
    ///
    /// 責務: 収集無効・非対応スナップショットの除外、拡張ヘッダー・高頻度件数・4条件ガード算出および非破壊通知を確認します。
    func testScheduleComputesSavesAndNotifiesForEndedSessionWithCompletedBatches() async throws {
        let sessionRepo = LoadSummaryFlowSessionRepositoryFake()
        let acquisitionRepo = LoadSummaryFlowAcquisitionRepositoryFake()
        let batchRepo = LoadSummaryFlowBatchRepositoryFake()
        let definitionRepo = StubOBDPIDDefinitionRepository(definitions: [
            makeDefinition(service: 0x22, pid: 0x1001, header: 0x7E0, pollingTier: .low, revision: 1, isDeprecated: false),
            makeDefinition(service: 0x22, pid: 0x1001, header: 0x7E0, pollingTier: .high, revision: 2, isDeprecated: false),
            makeDefinition(service: 0x01, pid: 0x0C, pollingTier: .normal, revision: 1, isDeprecated: false),
            makeDefinition(service: 0x01, pid: 0x05, pollingTier: .normal, revision: 1, isDeprecated: false)
        ])

        let session = makeEndedSession(account: "account-a")
        try sessionRepo.save(session)
        acquisitionRepo.manifests[session.id] = try makeManifest(snapshots: [
            // rev 2 が一致 -> .high (1件目)、拡張ヘッダーあり
            makeSnapshot(service: 0x22, pid: 0x1001, header: 0x7E0, support: .supported, enabled: true, revision: 2),
            // 定義DBには .normal だが標準高頻度4項目 -> .high (2件目)
            makeSnapshot(service: 0x01, pid: 0x0C, support: .supported, enabled: true, revision: 1),
            // 通常PID -> .normal
            makeSnapshot(service: 0x01, pid: 0x05, support: .supported, enabled: true, revision: 1),
            // 収集無効・非対応は activePIDCount 対象外（拡張ヘッダーでもカウントしない）
            makeSnapshot(service: 0x22, pid: 0x2002, header: 0x7E0, support: .unsupported, enabled: true, revision: 1),
            makeSnapshot(service: 0x01, pid: 0x0D, support: .supported, enabled: false, revision: 1)
        ])
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var batches: [AcquisitionBatchEvidence] = []
        for idx in 0..<10 {
            let start = base.addingTimeInterval(Double(idx * 20))
            batches.append(try makeBatch(ordinal: idx, state: .completed, startedAt: start, completedAt: start.addingTimeInterval(18.0)))
        }
        // 未完了・失敗バッチは除外されること
        batches.append(
            try makeBatch(
                ordinal: 10,
                state: .failed,
                startedAt: base.addingTimeInterval(300),
                completedAt: base.addingTimeInterval(350),
                failure: .cancelled
            )
        )
        batchRepo.batchesBySession[session.id] = batches

        var notified: [ConnectionSession] = []
        let flow = ConnectionSessionLoadSummaryFlow(
            sessionRepository: sessionRepo,
            acquisitionRepository: acquisitionRepo,
            batchRepository: batchRepo,
            definitionRepository: definitionRepo,
            onSummaryComputed: { notified.append($0) }
        )

        flow.schedule(for: session, activeAccountIdentifier: "account-a")
        await flow.waitUntilIdle()

        XCTAssertEqual(sessionRepo.saveLoadSummaryCallCount, 1)
        XCTAssertEqual(notified.count, 1)
        let summary = try XCTUnwrap(notified.first?.acquisitionLoadSummary)
        XCTAssertEqual(summary.completedBatchCount, 10)
        XCTAssertEqual(summary.validElapsedSeconds, 180.0, accuracy: 1e-6)
        XCTAssertTrue(summary.hasExtendedHeaderPID)
        XCTAssertEqual(summary.activePIDCount, 3)
        XCTAssertEqual(summary.highFrequencyPIDCount, 2)
        XCTAssertTrue(summary.isRateDegradedOrHighLoad)
    }

    /// 完了バッチ0件またはマニフェスト不在、およびガード対象セッションは保存せずスキップすることを検証します。
    ///
    /// 責務: 空/失敗バッチのみ・マニフェスト欠落・未終了・既集計・アカウント不一致で `nil` を維持し誤保存しないことを確認します。
    func testSkipsWhenNoCompletedBatchesManifestMissingOrGuardFails() async throws {
        let sessionRepo = LoadSummaryFlowSessionRepositoryFake()
        let acquisitionRepo = LoadSummaryFlowAcquisitionRepositoryFake()
        let batchRepo = LoadSummaryFlowBatchRepositoryFake()
        let definitionRepo = StubOBDPIDDefinitionRepository(definitions: [])

        var notified: [ConnectionSession] = []
        let flow = ConnectionSessionLoadSummaryFlow(
            sessionRepository: sessionRepo,
            acquisitionRepository: acquisitionRepo,
            batchRepository: batchRepo,
            definitionRepository: definitionRepo,
            onSummaryComputed: { notified.append($0) }
        )

        // 1. 完了バッチ 0 件（.failed のみ）
        let failedOnlySession = makeEndedSession(account: "account-a")
        try sessionRepo.save(failedOnlySession)
        acquisitionRepo.manifests[failedOnlySession.id] = try makeManifest(snapshots: [
            makeSnapshot(service: 0x01, pid: 0x0C, support: .supported, enabled: true, revision: 1)
        ])
        let base = Date(timeIntervalSince1970: 1_000)
        batchRepo.batchesBySession[failedOnlySession.id] = [
            try makeBatch(ordinal: 0, state: .failed, startedAt: base, completedAt: base.addingTimeInterval(5), failure: .cancelled)
        ]

        // 2. マニフェスト不在
        let missingManifestSession = makeEndedSession(account: "account-a")
        try sessionRepo.save(missingManifestSession)
        batchRepo.batchesBySession[missingManifestSession.id] = [
            try makeBatch(ordinal: 0, state: .completed, startedAt: base, completedAt: base.addingTimeInterval(5))
        ]

        // 3. 未終了 / 既集計 / 他アカウント
        let unended = ConnectionSession(accountIdentifier: "account-a", startedAt: base)
        var alreadySummarized = makeEndedSession(account: "account-a")
        alreadySummarized.acquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 10, completedBatchCount: 2, averageRoundDurationSeconds: 5,
            effectiveStandardHighRateHz: 0.2, hasExtendedHeaderPID: false,
            activePIDCount: 1, highFrequencyPIDCount: 1, isRateDegradedOrHighLoad: false
        )
        let foreign = makeEndedSession(account: "account-b")

        for candidate in [failedOnlySession, missingManifestSession, unended, alreadySummarized, foreign] {
            flow.schedule(for: candidate, activeAccountIdentifier: "account-a")
        }
        await flow.waitUntilIdle()

        XCTAssertEqual(sessionRepo.saveLoadSummaryCallCount, 0)
        XCTAssertTrue(notified.isEmpty)
    }

    /// `cancelAll()` により進行中タスクの結果が破棄され、保存も通知も行われないことを検証します。
    ///
    /// 責務: アカウント切替・サインアウト相当のキャンセル時に古い集計結果が新状態へ漏洩しないことを確認します。
    func testCancelAllDiscardsInFlightResultWithoutSavingOrNotifying() async throws {
        let gate = LoadSummaryFlowGate()
        activeGate = gate
        let sessionRepo = LoadSummaryFlowSessionRepositoryFake()
        let acquisitionRepo = LoadSummaryFlowAcquisitionRepositoryFake(gate: gate)
        let batchRepo = LoadSummaryFlowBatchRepositoryFake()
        let definitionRepo = StubOBDPIDDefinitionRepository(definitions: [])

        let session = makeEndedSession(account: "account-a")
        try sessionRepo.save(session)
        acquisitionRepo.manifests[session.id] = try makeManifest(snapshots: [
            makeSnapshot(service: 0x01, pid: 0x0C, support: .supported, enabled: true, revision: 1)
        ])
        let base = Date(timeIntervalSince1970: 1_000)
        batchRepo.batchesBySession[session.id] = [
            try makeBatch(ordinal: 0, state: .completed, startedAt: base, completedAt: base.addingTimeInterval(2))
        ]

        var notifiedCount = 0
        let flow = ConnectionSessionLoadSummaryFlow(
            sessionRepository: sessionRepo,
            acquisitionRepository: acquisitionRepo,
            batchRepository: batchRepo,
            definitionRepository: definitionRepo,
            onSummaryComputed: { _ in notifiedCount += 1 }
        )

        flow.schedule(for: session, activeAccountIdentifier: "account-a")
        await gate.waitUntilParked(session.id)

        flow.cancelAll()
        gate.release(session.id)
        await flow.waitUntilIdle()

        XCTAssertEqual(sessionRepo.saveLoadSummaryCallCount, 0)
        XCTAssertEqual(notifiedCount, 0)
    }

    /// 定義DBに該当PIDが存在しない場合でも `OBDPIDPollingPolicy.isStandardHighPriorityRequest` フォールバックで高頻度件数を数えることを検証します。
    ///
    /// 責務: DB定義不在時は標準高頻度4件のみを高頻度として計数し、拡張PIDや通常PIDは高頻度に誤算入しないことを確認します。
    func testCountsHighFrequencyPIDsViaStandardFallbackWhenDefinitionMissing() async throws {
        let sessionRepo = LoadSummaryFlowSessionRepositoryFake()
        let acquisitionRepo = LoadSummaryFlowAcquisitionRepositoryFake()
        let batchRepo = LoadSummaryFlowBatchRepositoryFake()
        // 定義DBは空（フォールバック経路のみ通す）
        let definitionRepo = StubOBDPIDDefinitionRepository(definitions: [])

        let session = makeEndedSession(account: "account-a")
        try sessionRepo.save(session)
        acquisitionRepo.manifests[session.id] = try makeManifest(snapshots: [
            makeSnapshot(service: 0x01, pid: 0x04, support: .supported, enabled: true, revision: 1),
            makeSnapshot(service: 0x01, pid: 0x0C, support: .supported, enabled: true, revision: 1),
            makeSnapshot(service: 0x01, pid: 0x0D, support: .supported, enabled: true, revision: 1),
            makeSnapshot(service: 0x01, pid: 0x11, support: .supported, enabled: true, revision: 1),
            makeSnapshot(service: 0x01, pid: 0x05, support: .supported, enabled: true, revision: 1),
            makeSnapshot(service: 0x22, pid: 0x1001, header: 0x7E0, support: .supported, enabled: true, revision: 1)
        ])
        let base = Date(timeIntervalSince1970: 2_000)
        batchRepo.batchesBySession[session.id] = [
            try makeBatch(ordinal: 0, state: .completed, startedAt: base, completedAt: base.addingTimeInterval(4.0))
        ]

        var notified: [ConnectionSession] = []
        let flow = ConnectionSessionLoadSummaryFlow(
            sessionRepository: sessionRepo,
            acquisitionRepository: acquisitionRepo,
            batchRepository: batchRepo,
            definitionRepository: definitionRepo,
            onSummaryComputed: { notified.append($0) }
        )

        flow.schedule(for: session, activeAccountIdentifier: "account-a")
        await flow.waitUntilIdle()

        let summary = try XCTUnwrap(notified.first?.acquisitionLoadSummary)
        XCTAssertEqual(summary.activePIDCount, 6)
        XCTAssertEqual(summary.highFrequencyPIDCount, 4)
        XCTAssertTrue(summary.hasExtendedHeaderPID)
    }

    private func makeEndedSession(account: String) -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: account, startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 300)
        session.endReason = .userDisconnected
        return session
    }

    private func makeDefinition(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        pollingTier: OBDPIDPollingTier,
        revision: Int,
        isDeprecated: Bool
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            nameKey: "test.\(pid)",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: pollingTier,
            isDeprecated: isDeprecated,
            sourceURI: "test://flow",
            revision: revision
        )
    }

    private func makeSnapshot(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        support: AcquisitionPIDCapabilitySupport,
        enabled: Bool,
        revision: Int?
    ) throws -> AcquisitionPIDDefinitionSnapshot {
        try AcquisitionPIDDefinitionSnapshot(
            request: OBDPIDRequest(service: service, pid: pid, header: header),
            capabilitySupport: support,
            isCollectionEnabled: enabled,
            definitionRevision: revision,
            requiredByteCount: 1,
            definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 1, expression: "A"),
            unit: "u",
            validityRange: nil
        )
    }

    private func makeManifest(snapshots: [AcquisitionPIDDefinitionSnapshot]) throws -> ConnectionSessionAcquisitionManifest {
        try ConnectionSessionAcquisitionManifest(
            manifestVersion: 1,
            applicationVersion: AcquisitionApplicationVersion(marketingVersion: "1.0", buildVersion: "1"),
            schemaContractVersion: 1,
            pollingPolicyVersion: 1,
            orderedRequestedPIDs: OrderedAcquisitionPIDSet(requests: snapshots.map(\.request)),
            pidDefinitions: snapshots,
            acquisitionPlatform: .macOS,
            modelInputManifestVersion: 1
        )
    }

    private func makeBatch(
        ordinal: Int,
        state: AcquisitionBatchCompletionState,
        startedAt: Date,
        completedAt: Date,
        failure: AcquisitionBatchFailure? = nil
    ) throws -> AcquisitionBatchEvidence {
        let req = try PIDRequestEvidence(
            requestOrdinal: 0,
            manifestPIDOrdinal: 0,
            dispatchState: .terminal,
            transportOutcome: state == .completed ? .responded : .cancelled,
            valueOutcome: state == .completed ? .decodedValid : .notEvaluated,
            rawSequence: state == .completed ? Int64(ordinal + 1) : nil,
            elapsedNanoseconds: 100,
            reasonCode: nil
        )
        return try AcquisitionBatchEvidence(
            identity: AcquisitionBatchIdentity(ordinal: Int64(ordinal)),
            generation: 1,
            policyTick: UInt(ordinal),
            isSelectionEvaluationComplete: true,
            startedAt: startedAt,
            completionState: state,
            completedAt: completedAt,
            failure: failure,
            requests: [req]
        )
    }
}
