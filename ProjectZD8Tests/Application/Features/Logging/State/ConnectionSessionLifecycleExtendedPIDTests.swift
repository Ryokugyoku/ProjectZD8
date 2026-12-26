import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionLifecycleModel` と実 GRDB 永続化を結合し、終了・途中更新・復帰時の `requiresExtendedPIDFormat` を検証します。
@MainActor
final class ConnectionSessionLifecycleExtendedPIDTests: XCTestCase {
    /// 拡張 PID チャンク保存と距離更新を挟んだ通常・無応答・切断終了で `requiresExtendedPIDFormat == true` が確定します。
    ///
    /// 責務: `activeSession.requiresExtendedPIDFormat == false` のまま `distanceObserved` と終了を迎えても、
    /// `lastEndedSession` と DB がともに `true` を保持することを確認します。
    func testLifecycleEndWithExtendedChunkAndDistanceSavePersistsTrueAcrossReasons() throws {
        let reasons: [ConnectionSessionEndReason] = [.vehicleNoResponse, .userDisconnected, .connectionLost]
        for (index, reason) in reasons.enumerated() {
            let harness = try LifecycleExtendedHarness(startTime: 1_000 + Double(index) * 500)
            let sessionID = ConnectionSessionID()
            harness.nextSessionID = sessionID

            harness.model.send(.accountIdentifierChanged("account"))
            harness.model.send(.startRequested)
            try harness.commitChunk(sessionID: sessionID, sequence: 0, segmentOrdinal: 0, batchOrdinal: 0, extended: true)

            harness.model.send(.distanceObserved(.init(source: .odometer, kilometers: 10_000)))
            harness.model.send(.distanceObserved(.init(source: .odometer, kilometers: 10_002.5)))
            harness.model.send(.endRequested(reason))

            XCTAssertEqual(harness.model.lastEndedSession?.id, sessionID, "reason=\(reason)")
            XCTAssertEqual(harness.model.lastEndedSession?.requiresExtendedPIDFormat, true, "reason=\(reason)")
            let stored = try XCTUnwrap(harness.sessions.sessions(for: "account").first { $0.id == sessionID })
            XCTAssertTrue(stored.requiresExtendedPIDFormat, "reason=\(reason)")
            XCTAssertEqual(stored.endReason, reason)
            XCTAssertTrue(try harness.storedRequiresExtendedPIDFormat(sessionID), "reason=\(reason)")
        }
    }

    /// プロセス復帰時の猶予切れ終了で `requiresExtendedPIDFormat == true` を維持します。
    ///
    /// 責務: 強制中断後に猶予切れで `.unexpectedTermination` 終了となる経路でも拡張形式フラグが欠落しないことを確認します。
    func testRelaunchRecoveryExpiredWithExtendedPIDPreservesTrue() throws {
        let expiredHarness = try LifecycleExtendedHarness(startTime: 1_000)
        let expiredID = ConnectionSessionID()
        expiredHarness.nextSessionID = expiredID
        expiredHarness.model.send(.accountIdentifierChanged("account"))
        expiredHarness.model.send(.startRequested)
        try expiredHarness.commitChunk(
            sessionID: expiredID, sequence: 0, segmentOrdinal: 0, batchOrdinal: 0,
            extended: true, observedAt: Date(timeIntervalSince1970: 1_020)
        )
        expiredHarness.model.send(.distanceObserved(.init(source: .odometer, kilometers: 500)))

        let relaunchedExpired = expiredHarness.makeModel(currentTime: 1_500)
        relaunchedExpired.send(.accountIdentifierChanged("account"))
        let expiredStored = try XCTUnwrap(expiredHarness.sessions.sessions(for: "account").first { $0.id == expiredID })
        XCTAssertEqual(expiredStored.endReason, .unexpectedTermination)
        XCTAssertTrue(expiredStored.requiresExtendedPIDFormat)
        XCTAssertTrue(try expiredHarness.storedRequiresExtendedPIDFormat(expiredID))
    }

    /// 再開前が標準 PID のみ（`false`）でも、猶予内再開後に `0x22` チャンクを追加して終了すると `true` が確定します。
    ///
    /// 責務: `resumableSession` 復元時点でインメモリ `requiresExtendedPIDFormat == false` のまま再開後 `0x22` 追加と終了を経ても `true` になることを確認します。
    func testRelaunchRecoveryResumedWithExtendedPIDAddedAfterResumePersistsTrue() throws {
        let resumedHarness = try LifecycleExtendedHarness(startTime: 2_000)
        let resumedID = ConnectionSessionID()
        resumedHarness.nextSessionID = resumedID
        resumedHarness.model.send(.accountIdentifierChanged("account"))
        resumedHarness.model.send(.startRequested)
        try resumedHarness.commitChunk(
            sessionID: resumedID, sequence: 0, segmentOrdinal: 0, batchOrdinal: 0,
            extended: false, observedAt: Date(timeIntervalSince1970: 2_020)
        )
        XCTAssertFalse(try resumedHarness.storedRequiresExtendedPIDFormat(resumedID))

        let relaunchedResumed = resumedHarness.makeModel(currentTime: 2_060)
        relaunchedResumed.send(.accountIdentifierChanged("account"))
        relaunchedResumed.send(.startRequested)
        relaunchedResumed.send(.vehicleUnregistered)
        XCTAssertEqual(relaunchedResumed.activeSession?.requiresExtendedPIDFormat, false)

        try resumedHarness.segments.beginSegment(
            ConnectionSessionSegment(
                segmentOrdinal: 1, startReason: .processRelaunched, acquisitionMode: .pidPolling,
                startedAt: Date(timeIntervalSince1970: 2_065), monotonicAnchorNanoseconds: 10, firstSequence: 1
            ),
            for: resumedID
        )
        try resumedHarness.commitChunk(
            sessionID: resumedID, sequence: 1, segmentOrdinal: 1, batchOrdinal: 1,
            extended: true, observedAt: Date(timeIntervalSince1970: 2_070)
        )
        relaunchedResumed.send(.endRequested(.vehicleNoResponse))

        XCTAssertEqual(relaunchedResumed.lastEndedSession?.id, resumedID)
        XCTAssertEqual(relaunchedResumed.lastEndedSession?.requiresExtendedPIDFormat, true)
        XCTAssertTrue(try resumedHarness.storedRequiresExtendedPIDFormat(resumedID))
    }
}

/// `ConnectionSessionLifecycleModel` 結合テスト向けの GRDB 永続化・時計ハーネスです。
@MainActor
private final class LifecycleExtendedHarness {
    /// テスト用インメモリ DB Queue です。
    let queue: DatabaseQueue
    /// セッション Repository です。
    let sessions: GRDBConnectionSessionRepository
    /// 取得証拠 Repository です。
    let acquisition: GRDBConnectionSessionAcquisitionRepository
    /// 取得チャンク Repository です。
    let chunks: GRDBConnectionSessionAcquisitionChunkRepository
    /// 取得区間 Repository です。
    let segments: GRDBConnectionSessionSegmentRepository
    /// 欠損区間 Repository です。
    let gaps: GRDBConnectionSessionGapRepository
    /// テスト内で進める現在時刻（エポック秒）です。
    var currentTime: TimeInterval
    /// 次に生成されるセッション ID です。
    var nextSessionID = ConnectionSessionID()
    /// 検証対象のライフサイクルモデルです。
    lazy var model: ConnectionSessionLifecycleModel = makeModel(currentTime: currentTime)

    /// すべての GRDB Repository を同一 Queue 上で初期化します。
    ///
    /// 責務: ライフサイクルモデルと実永続化層を接続したテストハーネスを組み立てます。
    init(startTime: TimeInterval) throws {
        queue = try DatabaseQueue()
        sessions = try GRDBConnectionSessionRepository(databaseQueue: queue)
        acquisition = try GRDBConnectionSessionAcquisitionRepository(databaseQueue: queue)
        chunks = try GRDBConnectionSessionAcquisitionChunkRepository(databaseQueue: queue)
        segments = try GRDBConnectionSessionSegmentRepository(databaseQueue: queue)
        gaps = try GRDBConnectionSessionGapRepository(databaseQueue: queue)
        currentTime = startTime
    }

    /// 指定時刻から開始する `ConnectionSessionLifecycleModel` を生成します。
    ///
    /// 責務: プロセス復帰テスト用に再生成可能なモデルインスタンスを提供します。
    func makeModel(currentTime: TimeInterval) -> ConnectionSessionLifecycleModel {
        self.currentTime = currentTime
        let recovery = RecoverRelaunchedConnectionSessionUseCase(
            rawLogRepository: sessions,
            segmentRepository: segments,
            gapRepository: gaps,
            terminationRepository: acquisition
        )
        return ConnectionSessionLifecycleModel(
            repository: sessions,
            rawLogRepository: sessions,
            acquisitionTerminationRepository: acquisition,
            now: {
                let value = Date(timeIntervalSince1970: self.currentTime)
                self.currentTime += 10
                return value
            },
            makeID: { self.nextSessionID },
            recoverRelaunchedSession: recovery
        )
    }

    /// 標準 PID または拡張 PID（`0x22` / `0x1029` / `0x7B0`）のチャンクと開始証跡を保存します。
    ///
    /// 責務: 取得チャンク保存を通じて親セッション行の `requiresExtendedPIDFormat` を条件付きで更新する経路を再現します。
    func commitChunk(
        sessionID: ConnectionSessionID,
        sequence: Int64,
        segmentOrdinal: Int,
        batchOrdinal: Int64,
        extended: Bool,
        observedAt: Date? = nil
    ) throws {
        let request = extended
            ? OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
            : OBDPIDRequest(service: 0x01, pid: 0x0C, header: nil)
        if segmentOrdinal == 0 {
            let definition = try AcquisitionPIDDefinitionSnapshot(
                request: request, capabilitySupport: .supported, isCollectionEnabled: true,
                definitionRevision: 1, requiredByteCount: 2,
                definitionIdentity: AcquisitionPIDDefinitionIdentity(canonicalizationVersion: 1, expression: "A"),
                unit: "unit", validityRange: .notDeclared
            )
            let manifest = try ConnectionSessionAcquisitionManifest(
                manifestVersion: 1,
                applicationVersion: AcquisitionApplicationVersion(marketingVersion: "1", buildVersion: "1"),
                schemaContractVersion: 1, pollingPolicyVersion: 1,
                orderedRequestedPIDs: OrderedAcquisitionPIDSet(requests: [request]),
                pidDefinitions: [definition],
                acquisitionPlatform: .iPhone, modelInputManifestVersion: 1
            )
            try acquisition.saveStartOnce(manifest: manifest, startedAt: Date(timeIntervalSince1970: 1), for: sessionID)
            try segments.beginSegment(
                ConnectionSessionSegment(
                    segmentOrdinal: 0, startReason: .initial, acquisitionMode: .pidPolling,
                    startedAt: Date(timeIntervalSince1970: 2), monotonicAnchorNanoseconds: 5, firstSequence: 0
                ),
                for: sessionID
            )
        }
        let timestamp = observedAt ?? Date(timeIntervalSince1970: currentTime)
        let entry = ConnectionSessionRawLogEntry(
            sequence: sequence, observedAt: timestamp, batchElapsedNanoseconds: 100,
            service: request.service, pid: request.pid, header: request.header, payload: [0x01, 0x02],
            monotonicNanoseconds: 5_000 + UInt64(sequence), segmentOrdinal: segmentOrdinal
        )
        let reqEvidence = try PIDRequestEvidence(
            requestOrdinal: 0, manifestPIDOrdinal: 0, dispatchState: .terminal,
            transportOutcome: .responded, valueOutcome: .decodedValid,
            rawSequence: sequence, elapsedNanoseconds: 50, reasonCode: nil
        )
        let batch = try AcquisitionBatchEvidence(
            identity: AcquisitionBatchIdentity(ordinal: batchOrdinal),
            generation: 1, policyTick: UInt(batchOrdinal), isSelectionEvaluationComplete: true,
            startedAt: timestamp, completionState: .completed, completedAt: timestamp,
            failure: nil, requests: [reqEvidence]
        )
        try chunks.commit(ConnectionSessionAcquisitionChunk(sessionID: sessionID, rawEntries: [entry], batches: [batch]))
    }

    /// DB 上の `requiresExtendedPIDFormat` 生値を取得します。
    ///
    /// 責務: 読込補正を経由せず SQLite テーブルの実保存フラグを確認します。
    func storedRequiresExtendedPIDFormat(_ sessionID: ConnectionSessionID) throws -> Bool {
        let key = sessionID.rawValue.uuidString.lowercased()
        let record = try XCTUnwrap(try queue.read { try ConnectionSessionRecord.fetchOne($0, key: key) })
        return record.requiresExtendedPIDFormat
    }
}
