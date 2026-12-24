import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SynchronizePublicPIDMasterUseCase` の差分取得・不正バッチ境界・ネガティブキャッシュ・バックオフ・非ブロッキング耐性を検証します。
@MainActor
final class SynchronizePublicPIDMasterUseCaseTests: XCTestCase {
    /// 初回同期・差分 `afterRevision` 送信・24時間 TTL スキップ・`executeImmediately` 強制同期を検証します。
    ///
    /// 責務: 正常取得後に GRDB 定義と同期状態が更新され、TTL 内は自動同期を省略し即時同期は通すことを確認します。
    func testIncrementalSyncNegativeCacheTTLAndImmediateExecution() async throws {
        let queue = try DatabaseQueue()
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let syncRepo = try GRDBPublicPIDMasterSyncStateRepository(databaseQueue: queue)
        let remote = PublicPIDMasterRemoteFake()
        var currentNow = Date(timeIntervalSince1970: 100_000)

        let defRev2 = makeZD8Def(pid: 0x1029, header: 0x7B0, revision: 2)
        await remote.setResults([PublicPIDMasterFetchResult(validDefinitions: [defRev2])])

        let useCase = SynchronizePublicPIDMasterUseCase(
            remotePort: remote,
            syncStateRepository: syncRepo,
            definitionRepository: defRepo,
            now: { currentNow }
        )

        XCTAssertFalse(useCase.hasSyncAttempt(for: "ZD8"))
        let first = await useCase.executeIfStale(vehicleModelCode: " zd8 ")
        XCTAssertEqual(first, .updated(appliedCount: 1, syncedRevision: 2, rejectedCount: 0))
        let q1 = await remote.queries
        XCTAssertEqual(q1.last?.afterRevision, 0)
        XCTAssertTrue(useCase.hasSyncAttempt(for: "ZD8"))
        XCTAssertEqual(try defRepo.definition(service: 0x22, pid: 0x1029, header: 0x7B0)?.revision, 2)

        // 1時間後は 24h TTL 内のためスキップ
        currentNow = currentNow.addingTimeInterval(3_600)
        let skipped = await useCase.executeIfStale(vehicleModelCode: "ZD8")
        XCTAssertEqual(skipped, .skipped)
        let q2 = await remote.queries
        XCTAssertEqual(q2.count, 1)

        // executeImmediately は TTL を無視し afterRevision = 2 で差分取得する（未知/0件時はネガティブキャッシュ）
        await remote.setResults([PublicPIDMasterFetchResult(validDefinitions: [])])
        let upToDate = await useCase.executeImmediately(vehicleModelCode: "ZD8")
        XCTAssertEqual(upToDate, .upToDate(revision: 2))
        let q3 = await remote.queries
        XCTAssertEqual(q3.count, 2)
        XCTAssertEqual(q3.last?.afterRevision, 2)

        // 24時間経過後は再度同期可能
        currentNow = currentNow.addingTimeInterval(86_400)
        await remote.setResults([PublicPIDMasterFetchResult(validDefinitions: [])])
        let refetched = await useCase.executeIfStale(vehicleModelCode: "ZD8")
        XCTAssertEqual(refetched, .upToDate(revision: 2))
        let q4 = await remote.queries
        XCTAssertEqual(q4.count, 3)
    }

    /// 不正バッチ混入時に `lastSyncedRevision` が不正レコード未満の連続正常改訂までのみ進む境界を検証します。
    ///
    /// 責務: rev 2 正常、rev 3 不正、rev 4 正常が混在しても `lastSyncedRevision == 2` に留まり再同期で 3 以降を取得できることを確認します。
    func testPartialRejectionCapsSyncedRevisionBeforeLowestRejectedRevision() async throws {
        let queue = try DatabaseQueue()
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let syncRepo = try GRDBPublicPIDMasterSyncStateRepository(databaseQueue: queue)
        let remote = PublicPIDMasterRemoteFake()
        let now = Date(timeIntervalSince1970: 200_000)

        let rev2 = makeZD8Def(pid: 0x1029, header: 0x7B0, revision: 2)
        let rev3InvalidWrite = OBDPIDDefinition(
            service: 0x2E, pid: 0x1030, header: 0x7B0, vehicleModelCode: "ZD8",
            nameKey: "pid.invalid", requiredByteCount: 1, formula: "A", unit: "u",
            minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: 3
        )
        let rev4 = makeZD8Def(pid: 0x10D2, header: 0x7A3, revision: 4)
        await remote.setResults([
            PublicPIDMasterFetchResult(
                validDefinitions: [rev2, rev3InvalidWrite, rev4],
                lowestRejectedRevision: nil,
                rejectedCount: 0
            )
        ])

        let useCase = SynchronizePublicPIDMasterUseCase(
            remotePort: remote,
            syncStateRepository: syncRepo,
            definitionRepository: defRepo,
            now: { now }
        )
        let outcome = await useCase.executeImmediately(vehicleModelCode: "ZD8")
        XCTAssertEqual(outcome, .updated(appliedCount: 2, syncedRevision: 2, rejectedCount: 1))

        let savedState = try XCTUnwrap(syncRepo.syncState(for: "ZD8"))
        XCTAssertEqual(savedState.lastSyncedRevision, 2)
        XCTAssertEqual(savedState.lastErrorCode, "rejected_definitions_1")
        XCTAssertNotNil(savedState.lastSyncedAt)
    }

    /// 全件不正時は `lastSyncedAt` を進めず、レート制限時は `retryAfterUntil` バックオフが働き、状態保存失敗も握りつぶさず完了することを検証します。
    ///
    /// 責務: `CKRetryAfter` バックオフ、`CancellationError` スキップ、`syncStateRepository` 書込失敗時の非ブロッキング完了を確認します。
    func testRateLimitBackoffAllRejectedAndSyncStatePersistenceFailureTolerance() async throws {
        let queue = try DatabaseQueue()
        let defRepo = try GRDBOBDPIDDefinitionRepository(databaseQueue: queue)
        let syncRepo = try GRDBPublicPIDMasterSyncStateRepository(databaseQueue: queue)
        let remote = PublicPIDMasterRemoteFake()
        var currentNow = Date(timeIntervalSince1970: 300_000)

        let useCase = SynchronizePublicPIDMasterUseCase(
            remotePort: remote,
            syncStateRepository: syncRepo,
            definitionRepository: defRepo,
            now: { currentNow }
        )

        await remote.setError(PublicPIDMasterRemoteError.rateLimited(retryAfterSeconds: 120, errorCode: "ck_7"))
        let failed = await useCase.executeImmediately(vehicleModelCode: "ZD8")
        XCTAssertEqual(failed, .failed)
        let backedOff = try XCTUnwrap(syncRepo.syncState(for: "ZD8"))
        XCTAssertEqual(backedOff.lastErrorCode, "ck_7")
        XCTAssertEqual(backedOff.retryAfterUntil, currentNow.addingTimeInterval(120))
        XCTAssertNil(backedOff.lastAttemptedAt)

        // バックオフ期限内は executeImmediately でも通信せずスキップ
        currentNow = currentNow.addingTimeInterval(60)
        await remote.setError(nil)
        let skippedDuringBackoff = await useCase.executeImmediately(vehicleModelCode: "ZD8")
        XCTAssertEqual(skippedDuringBackoff, .skipped)

        // 期限経過後に全件不正が返った場合は lastSyncedAt が nil のまま
        currentNow = currentNow.addingTimeInterval(61)
        await remote.setResults([
            PublicPIDMasterFetchResult(validDefinitions: [], lowestRejectedRevision: 1, rejectedCount: 1)
        ])
        let allRejected = await useCase.executeImmediately(vehicleModelCode: "ZD8")
        XCTAssertEqual(allRejected, .updated(appliedCount: 0, syncedRevision: 0, rejectedCount: 1))
        XCTAssertNil(try syncRepo.syncState(for: "ZD8")?.lastSyncedAt)

        // architect M-1 & H-1: upsertSyncState 失敗時も例外を外へ漏らさず完了し、diagnostics 境界へ通知されること
        let diagnosticsSpy = PublicPIDMasterSyncDiagnosticsSpy()
        let failingStateUseCase = SynchronizePublicPIDMasterUseCase(
            remotePort: remote,
            syncStateRepository: UnavailablePublicPIDMasterSyncStateRepository(),
            definitionRepository: defRepo,
            diagnostics: diagnosticsSpy,
            now: { currentNow }
        )
        await remote.setResults([
            PublicPIDMasterFetchResult(validDefinitions: [makeZD8Def(pid: 0x10E5, header: 0x7A2, revision: 5)])
        ])
        let outcome = await failingStateUseCase.executeImmediately(vehicleModelCode: "ZD8")
        XCTAssertEqual(outcome, .updated(appliedCount: 1, syncedRevision: 5, rejectedCount: 0))
        XCTAssertEqual(diagnosticsSpy.recordedFailures.map(\.vehicleModelCode), ["ZD8"])
        XCTAssertFalse(diagnosticsSpy.recordedFailures.isEmpty)

        await remote.setError(CancellationError())
        let cancelledOutcome = await failingStateUseCase.executeImmediately(vehicleModelCode: "ZD8")
        XCTAssertEqual(cancelledOutcome, .skipped)
        XCTAssertEqual(diagnosticsSpy.recordedFailures.count, 1)
        let invalidOutcome = await useCase.executeIfStale(vehicleModelCode: "INVALID!")
        XCTAssertEqual(invalidOutcome, .skipped)
    }

    private func makeZD8Def(pid: UInt16, header: UInt16, revision: Int) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22, pid: pid, header: header, responseHeader: header + 8,
            vehicleModelCode: "ZD8", nameKey: "obd.pid.zd8.\(pid)",
            requiredByteCount: 2, formula: "s16(A, B)", unit: "deg",
            minimumValue: -720, maximumValue: 720, sourceURI: "projectzd8://test", revision: revision
        )
    }
}

@MainActor
private final class PublicPIDMasterSyncDiagnosticsSpy: PublicPIDMasterSyncDiagnosticsPort {
    struct RecordedFailure {
        let vehicleModelCode: String
        let error: any Error
    }

    private(set) var recordedFailures: [RecordedFailure] = []

    func syncStatePersistenceFailed(vehicleModelCode: String, error: any Error) {
        recordedFailures.append(RecordedFailure(vehicleModelCode: vehicleModelCode, error: error))
    }
}

private actor PublicPIDMasterRemoteFake: PublicPIDMasterRemotePort {
    struct Query: Equatable {
        let vehicleModelCode: String
        let afterRevision: Int
    }

    private var results: [PublicPIDMasterFetchResult] = []
    private var error: (any Error)?
    private(set) var queries: [Query] = []

    func setResults(_ values: [PublicPIDMasterFetchResult]) { results = values }
    func setError(_ value: (any Error)?) { error = value }

    func fetchDefinitions(vehicleModelCode: String, afterRevision: Int) async throws -> PublicPIDMasterFetchResult {
        queries.append(Query(vehicleModelCode: vehicleModelCode, afterRevision: afterRevision))
        if let error { throw error }
        return results.isEmpty ? PublicPIDMasterFetchResult(validDefinitions: []) : results.removeFirst()
    }
}
