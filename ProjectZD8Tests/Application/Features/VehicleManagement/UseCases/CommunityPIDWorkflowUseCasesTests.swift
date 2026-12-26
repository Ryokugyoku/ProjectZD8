import CryptoKit
import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SubmitCommunityPIDUseCase`・`SubmitPIDReliabilityReportUseCase`・`SynchronizeCommunityPIDUseCase` のワークフローを検証します。
@MainActor
final class CommunityPIDWorkflowUseCasesTests: XCTestCase {
    private final class StubRemotePort: CommunityPIDSubmissionRemotePort, @unchecked Sendable {
        var submitDefinitionHandler: @Sendable (CommunityPIDSubmission) async throws -> CommunityPIDSubmission = { $0 }
        var fetchSubmissionsHandler: @Sendable (String) async throws -> [CommunityPIDSubmission] = { _ in [] }
        var submitReportHandler: @Sendable (CommunityPIDReliabilityReport) async throws -> Void = { _ in }
        var fetchReportsHandler: @Sendable (String, String, Date, Date, Int) async throws -> [CommunityPIDReliabilityReport] = { _, _, _, _, _ in [] }
        var fetchSubmissionsCallCount = 0
        var fetchReportsCallCount = 0
        var capturedReportQuery: (key: String, digest: String, since: Date, until: Date, limit: Int)?

        func submitDefinition(_ submission: CommunityPIDSubmission) async throws -> CommunityPIDSubmission {
            try await submitDefinitionHandler(submission)
        }
        func fetchSubmission(recordName: String) async throws -> CommunityPIDSubmission? { nil }
        func fetchSubmissions(vehicleModelCode: String) async throws -> [CommunityPIDSubmission] {
            fetchSubmissionsCallCount += 1
            return try await fetchSubmissionsHandler(vehicleModelCode)
        }
        func submitReliabilityReport(_ report: CommunityPIDReliabilityReport) async throws {
            try await submitReportHandler(report)
        }
        func fetchReliabilityReport(recordName: String) async throws -> CommunityPIDReliabilityReport? { nil }
        func fetchReliabilityReports(
            definitionKey: String, reportedFormulaDigest: String, since earliestDate: Date, until latestDate: Date, limit: Int
        ) async throws -> [CommunityPIDReliabilityReport] {
            fetchReportsCallCount += 1
            capturedReportQuery = (definitionKey, reportedFormulaDigest, earliestDate, latestDate, limit)
            return try await fetchReportsHandler(definitionKey, reportedFormulaDigest, earliestDate, latestDate, limit)
        }
    }

    @MainActor
    private struct CustomRepoSpy: CustomOBDPIDDefinitionRepository {
        struct ForcedError: Error {}
        final class State: @unchecked Sendable { var shouldFailStatusUpdate = false }
        let base: GRDBCustomOBDPIDDefinitionRepository
        let state = State()
        var shouldFailStatusUpdate: Bool {
            get { state.shouldFailStatusUpdate }
            nonmutating set { state.shouldFailStatusUpdate = newValue }
        }

        func activeDefinitions(for accountIdentifier: String) throws -> [CustomOBDPIDDefinition] {
            try base.activeDefinitions(for: accountIdentifier)
        }
        func activeDefinitions(for accountIdentifier: String, vehicleID: VehicleID, includeShared: Bool) throws -> [CustomOBDPIDDefinition] {
            try base.activeDefinitions(for: accountIdentifier, vehicleID: vehicleID, includeShared: includeShared)
        }
        func definition(id: UUID, for accountIdentifier: String) throws -> CustomOBDPIDDefinition? {
            try base.definition(id: id, for: accountIdentifier)
        }
        func upsert(_ definition: CustomOBDPIDDefinition) throws { try base.upsert(definition) }
        func markDeleted(id: UUID, for accountIdentifier: String, deletedAt: Date) throws {
            try base.markDeleted(id: id, for: accountIdentifier, deletedAt: deletedAt)
        }
        func updateCommunityStatus(
            id: UUID, for accountIdentifier: String, status: CommunitySubmissionStatus, recordName: String?, updatedAt: Date
        ) throws {
            if shouldFailStatusUpdate { throw ForcedError() }
            try base.updateCommunityStatus(id: id, for: accountIdentifier, status: status, recordName: recordName, updatedAt: updatedAt)
        }
        func deleteAll(forVehicleID vehicleID: VehicleID, accountIdentifier: String) throws {
            try base.deleteAll(forVehicleID: vehicleID, accountIdentifier: accountIdentifier)
        }
        func deleteAll(for accountIdentifier: String) throws { try base.deleteAll(for: accountIdentifier) }
    }

    /// `SubmitCommunityPIDUseCase` の正常登録・上書き反映・状態更新失敗時の補償取消を検証します。
    ///
    /// 責務: `csub-<UUID>` 採番・`.pending` 遷移・アウトボックス保存と、ステータス更新失敗時の待機行キャンセルを確認します。
    func testSubmitCommunityPIDSuccessOverridesAndCompensationRollback() throws {
        let queue = try DatabaseQueue()
        let customRepo = CustomRepoSpy(base: try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue))
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let fixedNow = Date(timeIntervalSince1970: 1_700_000_000)
        let customID = UUID(uuidString: "00000000-0000-0000-0000-000000000111")!
        let subID = UUID(uuidString: "00000000-0000-0000-0000-000000000222")!
        var uuids = [
            subID,
            UUID(uuidString: "00000000-0000-0000-0000-000000000333")!,
            UUID(uuidString: "00000000-0000-0000-0000-000000000444")!,
            UUID(uuidString: "00000000-0000-0000-0000-000000000555")!
        ]
        try customRepo.upsert(makeCustom(customID, "acc-1", 0x22, 0x1029, 0x7B0, "ZD8", fixedNow))

        let useCase = SubmitCommunityPIDUseCase(
            customPIDRepository: customRepo,
            cacheRepository: cacheRepo,
            reporterFingerprint: CommunityPIDReporterFingerprint.value(for:),
            sha256Hex: sha256Hex,
            now: { fixedNow },
            makeUUID: { uuids.removeFirst() }
        )
        let req = SubmitCommunityPIDUseCase.Request(
            customPIDID: customID, hasAcceptedLicenseAttestation: true,
            sourceURI: "https://example.com/zd8/oil", displayName: "Oil Temp Override",
            notes: "Verified with thermocouple", sampleHexPayload: [0x64],
            canonicalMetricKey: "oil_temp", category: .thermalManagement
        )
        let submission = try useCase.submit(accountIdentifier: "acc-1", request: req)
        XCTAssertEqual(submission.recordName, "csub-00000000-0000-0000-0000-000000000222")
        XCTAssertEqual(submission.reviewStatus, .pending)
        XCTAssertEqual(submission.definition.sourceURI, "https://example.com/zd8/oil")
        XCTAssertEqual(submission.definition.masterSource, .cloudkitPublic)
        XCTAssertEqual(submission.displayName, "Oil Temp Override")
        XCTAssertEqual(try customRepo.definition(id: customID, for: "acc-1")?.communitySubmissionStatus, .pending)
        XCTAssertEqual(try cacheRepo.pendingOutboxEntries(for: "acc-1").count, 1)

        let rollbackTarget = makeCustom(UUID(), "acc-1", 0x22, 0x1030, 0x7B0, "ZD8", fixedNow)
        try customRepo.upsert(rollbackTarget)
        customRepo.shouldFailStatusUpdate = true
        let rollbackReq = SubmitCommunityPIDUseCase.Request(
            customPIDID: rollbackTarget.id, hasAcceptedLicenseAttestation: true, sourceURI: "https://example.com/zd8/p2"
        )
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: rollbackReq))
        XCTAssertEqual(try cacheRepo.outboxEntries(for: "acc-1", kind: .submission, since: nil).count, 1)
        XCTAssertEqual(try customRepo.definition(id: rollbackTarget.id, for: "acc-1")?.communitySubmissionStatus, .notSubmitted)
    }

    /// `SubmitCommunityPIDUseCase` の同意未了・禁止パターン・`0x01` 拒否・10/11 日次クォータ境界を検証します。
    ///
    /// 責務: 入力/検証エラーの拒否と、24時間窓外除外を含む 10件許可・11件目超過エラーを確認します。
    func testSubmitCommunityPIDRejectsInvalidInputsAndDailyQuota() throws {
        let queue = try DatabaseQueue()
        let customRepo = CustomRepoSpy(base: try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue))
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let validDef = makeCustom(UUID(), "acc-1", 0x22, 0x1029, 0x7B0, "ZD8", now)
        let stdDef = makeCustom(UUID(), "acc-1", 0x01, 0x05, nil, nil, now)
        let deletedDef = makeCustom(UUID(), "acc-1", 0x22, 0x1031, 0x7B0, "ZD8", now)
        try customRepo.upsert(validDef)
        try customRepo.upsert(stdDef)
        try customRepo.upsert(deletedDef)
        try customRepo.markDeleted(id: deletedDef.id, for: "acc-1", deletedAt: now)

        let useCase = SubmitCommunityPIDUseCase(
            customPIDRepository: customRepo, cacheRepository: cacheRepo,
            reporterFingerprint: CommunityPIDReporterFingerprint.value(for:), sha256Hex: sha256Hex, now: { now }
        )
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "  ", request: .init(customPIDID: validDef.id, hasAcceptedLicenseAttestation: true))) {
            XCTAssertEqual($0 as? SubmitCommunityPIDUseCase.Error, .emptyAccountIdentifier)
        }
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: .init(customPIDID: validDef.id, hasAcceptedLicenseAttestation: false))) {
            XCTAssertEqual($0 as? SubmitCommunityPIDUseCase.Error, .licenseAttestationRequired)
        }
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: .init(customPIDID: deletedDef.id, hasAcceptedLicenseAttestation: true))) {
            XCTAssertEqual($0 as? SubmitCommunityPIDUseCase.Error, .customDefinitionNotFound)
        }
        let stdReq = SubmitCommunityPIDUseCase.Request(customPIDID: stdDef.id, hasAcceptedLicenseAttestation: true, sourceURI: "https://example.com/a")
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: stdReq)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .standardPIDNotAllowedInCommunitySubmission)
        }
        let obdbReq = SubmitCommunityPIDUseCase.Request(customPIDID: validDef.id, hasAcceptedLicenseAttestation: true, sourceURI: "https://obdb.org/pid")
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: obdbReq)) {
            XCTAssertTrue($0 is PIDDefinitionValidationError)
        }
        let localURIReq = SubmitCommunityPIDUseCase.Request(customPIDID: validDef.id, hasAcceptedLicenseAttestation: true, sourceURI: nil)
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: localURIReq)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .localSourceURINotAllowedInPublicOrSubmission)
        }

        let okReq = SubmitCommunityPIDUseCase.Request(customPIDID: validDef.id, hasAcceptedLicenseAttestation: true, sourceURI: "https://example.com/ok")
        let emptyFP = SubmitCommunityPIDUseCase(
            customPIDRepository: customRepo, cacheRepository: cacheRepo, reporterFingerprint: { _ in " " }, sha256Hex: sha256Hex, now: { now }
        )
        XCTAssertThrowsError(try emptyFP.submit(accountIdentifier: "acc-1", request: okReq)) {
            XCTAssertEqual($0 as? SubmitCommunityPIDUseCase.Error, .invalidReporterFingerprint)
        }

        try cacheRepo.enqueueOutboxEntry(makeOutbox("acc-1", validDef.id, .submission, nil, Data("{}".utf8), .queued, 0, now.addingTimeInterval(-86_401)))
        for idx in 0..<9 {
            let ts = now.addingTimeInterval(-Double(idx + 1))
            try cacheRepo.enqueueOutboxEntry(makeOutbox("acc-1", validDef.id, .submission, nil, Data("{}".utf8), .queued, 0, ts))
        }
        _ = try useCase.submit(accountIdentifier: "acc-1", request: okReq)
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: okReq)) {
            XCTAssertEqual($0 as? SubmitCommunityPIDUseCase.Error, .dailySubmissionQuotaExceeded(limit: 10))
        }
    }

    /// `SubmitPIDReliabilityReportUseCase` の入力検証・同一定義 3/4 境界・全体 20/21 境界を検証します。
    ///
    /// 責務: `prep-<UUID>` 採番・0サンプル許容・負サンプル拒否・2段階日次クォータ上限を確認します。
    func testSubmitReliabilityReportValidatesAndEnforces24HourQuotas() throws {
        let queue = try DatabaseQueue()
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let useCase = SubmitPIDReliabilityReportUseCase(
            cacheRepository: cacheRepo, reporterFingerprint: CommunityPIDReporterFingerprint.value(for:),
            sha256Hex: sha256Hex, now: { now }
        )

        let defA = makeCustom(UUID(), "acc-1", 0x22, 0x1029, 0x7B0, "ZD8", now).definition
        let noModelDef = makeCustom(UUID(), "acc-1", 0x01, 0x05, nil, nil, now).definition
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "", request: .init(definition: defA, outcome: .successValid, observedSampleCount: 1))) {
            XCTAssertEqual($0 as? SubmitPIDReliabilityReportUseCase.Error, .emptyAccountIdentifier)
        }
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: .init(definition: defA, outcome: .timeout, observedSampleCount: -1))) {
            XCTAssertEqual($0 as? SubmitPIDReliabilityReportUseCase.Error, .invalidObservedSampleCount)
        }
        XCTAssertThrowsError(
            try useCase.submit(accountIdentifier: "acc-1", request: .init(definition: noModelDef, outcome: .successValid, observedSampleCount: 5))
        ) {
            XCTAssertEqual($0 as? SubmitPIDReliabilityReportUseCase.Error, .invalidVehicleModelCode)
        }

        let oldReport = CommunityPIDReliabilityReport(
            definitionKey: defA.definitionKey, vehicleModelCode: "ZD8",
            signal: .init(reporterFingerprint: "fp", outcome: .successValid, observedSampleCount: 1, reportedFormulaDigest: "d", reportedAt: now)
        )
        let oldData = try JSONEncoder().encode(oldReport)
        try cacheRepo.enqueueOutboxEntry(makeOutbox("acc-1", nil, .report, nil, oldData, .queued, 0, now.addingTimeInterval(-86_401)))
        for _ in 0..<3 {
            let req = SubmitPIDReliabilityReportUseCase.Request(
                definition: defA, outcome: .successValid, hasReferenceMeterVerification: true, observedSampleCount: 0
            )
            let report = try useCase.submit(accountIdentifier: "acc-1", request: req)
            XCTAssertTrue(report.recordName.hasPrefix("prep-"))
        }
        XCTAssertThrowsError(try useCase.submit(accountIdentifier: "acc-1", request: .init(definition: defA, outcome: .successValid, observedSampleCount: 5))) {
            XCTAssertEqual($0 as? SubmitPIDReliabilityReportUseCase.Error, .dailyDefinitionReportQuotaExceeded(definitionKey: defA.definitionKey, limit: 3))
        }

        for index in 1...17 {
            let otherDef = makeCustom(UUID(), "acc-1", 0x22, UInt16(0x2000 + index), 0x7B0, "ZD8", now).definition
            _ = try useCase.submit(accountIdentifier: "acc-1", request: .init(definition: otherDef, outcome: .successValid, observedSampleCount: 10))
        }
        let overflowDef = makeCustom(UUID(), "acc-1", 0x22, 0x3000, 0x7B0, "ZD8", now).definition
        XCTAssertThrowsError(
            try useCase.submit(accountIdentifier: "acc-1", request: .init(definition: overflowDef, outcome: .successValid, observedSampleCount: 10))
        ) {
            XCTAssertEqual($0 as? SubmitPIDReliabilityReportUseCase.Error, .dailyTotalReportQuotaExceeded(limit: 20))
        }
    }

    /// `SynchronizeCommunityPIDUseCase.flushOutbox` の `.uploading` 復旧・送信・リトライ上限5・レート制限中断・キャンセルを検証します。
    ///
    /// 責務: `recoverStuckUploadingEntries` 動作、投稿/報告送信、5回上限スキップ、429停止、キャンセル復元を確認します。
    func testFlushOutboxRecoversUploadingHandlesRetryRateLimitAndCancel() async throws {
        let queue = try DatabaseQueue()
        let customRepo = CustomRepoSpy(base: try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue))
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let remote = StubRemotePort()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let custom = makeCustom(UUID(), "acc-1", 0x22, 0x1029, 0x7B0, "ZD8", now)
        try customRepo.upsert(custom)

        let subPayload = CommunityPIDSubmission(
            submissionDigest: "dig-1", reporterFingerprint: "fp-1", definition: custom.definition,
            displayName: "Oil", licenseAttestedAt: now, submittedAt: now
        )
        let stuckSubEntry = makeOutbox(
            "acc-1", custom.id, .submission, subPayload.recordName, try JSONEncoder().encode(subPayload),
            .uploading, 0, now.addingTimeInterval(-4)
        )
        let reportPayload = CommunityPIDReliabilityReport(
            definitionKey: custom.definition.definitionKey, vehicleModelCode: "ZD8",
            signal: .init(reporterFingerprint: "fp-1", outcome: .successValid, observedSampleCount: 5, reportedFormulaDigest: "fd", reportedAt: now)
        )
        let repData = try JSONEncoder().encode(reportPayload)
        let retry4Report = makeOutbox("acc-1", nil, .report, reportPayload.recordName, repData, .failed, 4, now.addingTimeInterval(-3))
        let exhaustedEntry = makeOutbox("acc-1", nil, .report, nil, repData, .failed, 5, now.addingTimeInterval(-2))
        let cancelledEntry = makeOutbox("acc-1", nil, .report, nil, repData, .queued, 0, now.addingTimeInterval(-1))
        for entry in [stuckSubEntry, retry4Report, exhaustedEntry, cancelledEntry] {
            try cacheRepo.enqueueOutboxEntry(entry)
        }

        remote.submitDefinitionHandler = { sub in
            CommunityPIDSubmission(
                id: sub.id, recordName: sub.recordName, submissionDigest: sub.submissionDigest,
                reporterFingerprint: sub.reporterFingerprint, definition: sub.definition, displayName: sub.displayName,
                licenseAttestedAt: sub.licenseAttestedAt, reviewStatus: .approved, submittedAt: sub.submittedAt
            )
        }
        remote.submitReportHandler = { rep in
            if rep.recordName == reportPayload.recordName {
                throw CommunityPIDSubmissionRemoteError.rateLimited(retryAfterSeconds: 45, errorCode: "ck_7")
            }
        }
        let useCase = SynchronizeCommunityPIDUseCase(
            remotePort: remote, cacheRepository: cacheRepo, customPIDRepository: customRepo,
            sha256Hex: sha256Hex, maxRetryCount: 5, now: { now }
        )

        let emptySummary = try await useCase.flushOutbox(for: "  ")
        XCTAssertEqual(emptySummary, .init(sentCount: 0, failedCount: 0, skippedExhaustedCount: 0, rateLimitedRetryAfterSeconds: nil, cancelled: false))

        let summary = try await useCase.flushOutbox(for: "acc-1")
        XCTAssertEqual(summary, .init(sentCount: 1, failedCount: 1, skippedExhaustedCount: 0, rateLimitedRetryAfterSeconds: 45, cancelled: false))
        XCTAssertEqual(try customRepo.definition(id: custom.id, for: "acc-1")?.communitySubmissionStatus, .approved)

        remote.submitReportHandler = { _ in throw CancellationError() }
        let cancelSummary = try await useCase.flushOutbox(for: "acc-1")
        XCTAssertEqual(cancelSummary.skippedExhaustedCount, 2)
        XCTAssertTrue(cancelSummary.cancelled)
        let pendingAfterCancel = try cacheRepo.pendingOutboxEntries(for: "acc-1")
        XCTAssertTrue(pendingAfterCancel.contains(where: { $0.id == retry4Report.id && $0.retryCount == 5 && $0.status == .failed }))
        XCTAssertTrue(pendingAfterCancel.contains(where: { $0.id == cancelledEntry.id && $0.status == .queued }))
    }

    /// `loadSubmissions` と `loadReliabilityScore` の TTL キャッシュヒット/ミス・C-5 ウィンドウ・ローカル状態同期・スコア算出を検証します。
    ///
    /// 責務: キャッシュ利用によるリモート抑止、期限切れ/`forceRefresh` 再取得、365日+24h境界、`.high` スコア算出を確認します。
    func testLoadSubmissionsAndReliabilityScoreRespectTTLCacheAndC5Bounds() async throws {
        let queue = try DatabaseQueue()
        let customRepo = CustomRepoSpy(base: try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue))
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let remote = StubRemotePort()
        var currentNow = Date(timeIntervalSince1970: 1_700_000_000)

        let localPending = CustomOBDPIDDefinition(
            id: UUID(), accountIdentifier: "acc-1",
            definition: makeCustom(UUID(), "acc-1", 0x22, 0x1029, 0x7B0, "ZD8", currentNow).definition,
            displayName: "Local Oil", communitySubmissionStatus: .pending,
            communityRecordName: "csub-sync-1", updatedAt: currentNow
        )
        try customRepo.upsert(localPending)
        let approvedRemote = CommunityPIDSubmission(
            recordName: "csub-sync-1", submissionDigest: "dig", reporterFingerprint: "fp",
            definition: localPending.definition, displayName: "Local Oil",
            licenseAttestedAt: currentNow, reviewStatus: .approved, submittedAt: currentNow
        )
        remote.fetchSubmissionsHandler = { _ in [approvedRemote] }

        let targetDigest = SynchronizeCommunityPIDUseCase.makeFormulaDigest(for: localPending.definition, sha256Hex: sha256Hex)
        let signals = [
            PIDReliabilitySignal(
                reporterFingerprint: "fp1", outcome: .successValid, hasReferenceMeterVerification: true,
                observedSampleCount: 15, reportedFormulaDigest: targetDigest, reportedAt: currentNow
            ),
            PIDReliabilitySignal(
                reporterFingerprint: "fp2", outcome: .successValid, hasReferenceMeterVerification: false,
                observedSampleCount: 12, reportedFormulaDigest: targetDigest, reportedAt: currentNow
            ),
            PIDReliabilitySignal(
                reporterFingerprint: "fp3", outcome: .successValid, hasReferenceMeterVerification: false,
                observedSampleCount: 10, reportedFormulaDigest: targetDigest, reportedAt: currentNow
            )
        ]
        remote.fetchReportsHandler = { key, _, _, _, _ in
            signals.map { CommunityPIDReliabilityReport(definitionKey: key, vehicleModelCode: "ZD8", signal: $0) }
        }

        let useCase = SynchronizeCommunityPIDUseCase(
            remotePort: remote, cacheRepository: cacheRepo, customPIDRepository: customRepo,
            sha256Hex: sha256Hex, now: { currentNow }
        )
        let invalidSubs = try await useCase.loadSubmissions(forVehicleModelCode: "BAD!", accountIdentifier: "acc-1")
        XCTAssertTrue(invalidSubs.isEmpty)

        let firstSubs = try await useCase.loadSubmissions(forVehicleModelCode: " zd8 ", accountIdentifier: "acc-1", ttl: 60)
        XCTAssertEqual(firstSubs, [approvedRemote])
        XCTAssertEqual(remote.fetchSubmissionsCallCount, 1)
        XCTAssertEqual(try customRepo.definition(id: localPending.id, for: "acc-1")?.communitySubmissionStatus, .approved)

        currentNow = currentNow.addingTimeInterval(30)
        _ = try await useCase.loadSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: "acc-1", ttl: 60)
        XCTAssertEqual(remote.fetchSubmissionsCallCount, 1)
        currentNow = currentNow.addingTimeInterval(31)
        _ = try await useCase.loadSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: "acc-1", ttl: 60)
        XCTAssertEqual(remote.fetchSubmissionsCallCount, 2)

        let score1 = try await useCase.loadReliabilityScore(for: localPending.definition, accountIdentifier: "acc-1", ttl: 60, limit: 150)
        XCTAssertEqual(score1.grade, .high)
        XCTAssertEqual(remote.fetchReportsCallCount, 1)
        XCTAssertEqual(remote.capturedReportQuery?.since, currentNow.addingTimeInterval(-365 * 86_400))
        XCTAssertEqual(remote.capturedReportQuery?.until, currentNow.addingTimeInterval(86_400))
        XCTAssertEqual(remote.capturedReportQuery?.limit, 150)

        let scoreCached = try await useCase.loadReliabilityScore(for: localPending.definition, accountIdentifier: "acc-1", ttl: 60)
        XCTAssertEqual(scoreCached.grade, .high)
        XCTAssertEqual(remote.fetchReportsCallCount, 1)

        _ = try await useCase.loadReliabilityScore(for: localPending.definition, accountIdentifier: "acc-1", forceRefresh: true, ttl: 60)
        XCTAssertEqual(remote.fetchReportsCallCount, 2)
    }

    /// `resolveEffectiveDefinitions` の重複優先順位と `makeFormulaDigest` の正規化JSON規則を検証します。
    ///
    /// 責務: 公式verified > 承認verified > 承認experimental > 端末独自experimental の優先採用、非破壊並存、除外条件を確認します。
    func testResolveEffectiveDefinitionsPriorityAndMakeFormulaDigest() throws {
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: DatabaseQueue())
        let useCase = SynchronizeCommunityPIDUseCase(remotePort: StubRemotePort(), cacheRepository: cacheRepo, sha256Hex: sha256Hex)

        var capturedCanonicalJSON: String?
        let baseDef = makeCustom(UUID(), "acc-1", 0x22, 0x1029, 0x7B0, "ZD8", Date(timeIntervalSince1970: 100)).definition
        let digestDef = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, vehicleModelCode: "ZD8",
            nameKey: "k", requiredByteCount: nil, formula: "  A * 2 ", unit: " rpm ",
            minimumValue: .infinity, maximumValue: nil, sourceURI: "https://example.com/a", revision: 1
        )
        _ = SynchronizeCommunityPIDUseCase.makeFormulaDigest(for: digestDef, sha256Hex: { src in capturedCanonicalJSON = src; return "h" })
        XCTAssertEqual(capturedCanonicalJSON, #"{"formula":"A * 2","maximumValue":null,"minimumValue":null,"requiredByteCount":null,"unit":"rpm"}"#)

        let officialVerified = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, vehicleModelCode: "ZD8", nameKey: "k1",
            requiredByteCount: 1, formula: "A", unit: "°C", minimumValue: 0, maximumValue: 100,
            verificationStatus: .verified, masterSource: .cloudkitPublic, sourceURI: "https://example.com/1",
            revision: 2, originKind: .officialAdmin
        )
        let communityVerified = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, vehicleModelCode: "ZD8", nameKey: "k2",
            requiredByteCount: 1, formula: "A", unit: "°C", minimumValue: 0, maximumValue: 100,
            verificationStatus: .verified, masterSource: .cloudkitPublic, sourceURI: "https://example.com/2",
            revision: 3, originKind: .communityApproved
        )
        let communityExp = OBDPIDDefinition(
            service: 0x22, pid: 0x1030, header: 0x7B0, vehicleModelCode: "ZD8", nameKey: "k3",
            requiredByteCount: 1, formula: "A", unit: "°C", minimumValue: 0, maximumValue: 100,
            verificationStatus: .experimental, masterSource: .cloudkitPublic, sourceURI: "https://example.com/3",
            revision: 1, originKind: .communityApproved
        )
        let deprecatedPub = OBDPIDDefinition(
            service: 0x22, pid: 0x1099, header: 0x7B0, vehicleModelCode: "ZD8", nameKey: "k4",
            requiredByteCount: 1, formula: "A", unit: "°C", minimumValue: 0, maximumValue: 100,
            verificationStatus: .verified, isDeprecated: true, masterSource: .cloudkitPublic,
            sourceURI: "https://example.com/4", revision: 1, originKind: .officialAdmin
        )

        let localDup1 = makeCustom(UUID(), "acc-1", 0x22, 0x1029, 0x7B0, "ZD8", Date(timeIntervalSince1970: 100))
        let localDup2 = makeCustom(UUID(), "acc-1", 0x22, 0x1030, 0x7B0, "ZD8", Date(timeIntervalSince1970: 100))
        let localOnlyOlder = makeCustom(UUID(), "acc-1", 0x22, 0x1040, 0x7B0, "ZD8", Date(timeIntervalSince1970: 10))
        let localOnlyNewer = makeCustom(UUID(), "acc-1", 0x22, 0x1040, 0x7B0, "ZD8", Date(timeIntervalSince1970: 20))
        let deletedLocal = CustomOBDPIDDefinition(
            id: UUID(), accountIdentifier: "acc-1", definition: baseDef, displayName: "Deleted",
            updatedAt: Date(timeIntervalSince1970: 30), deletedAt: Date(timeIntervalSince1970: 40)
        )
        let otherModelLocal = makeCustom(UUID(), "acc-1", 0x22, 0x1050, 0x7B0, "ZN8", Date(timeIntervalSince1970: 100))

        let resolved = useCase.resolveEffectiveDefinitions(
            publicDefinitions: [communityVerified, officialVerified, communityExp, deprecatedPub],
            localCustomDefinitions: [localDup1, localDup2, localOnlyOlder, localOnlyNewer, deletedLocal, otherModelLocal],
            forVehicleModelCode: "zd8"
        )
        XCTAssertEqual(resolved.map(\.definition.pid), [0x1029, 0x1030, 0x1040])
        XCTAssertEqual(resolved[0].definition.originKind, .officialAdmin)
        XCTAssertTrue(resolved[0].isPromotedLocalDuplicate)
        XCTAssertEqual(resolved[0].supersededLocalDefinitions, [localDup1])
        XCTAssertEqual(resolved[1].definition.originKind, .communityApproved)
        XCTAssertFalse(resolved[1].isPromotedLocalDuplicate)
        XCTAssertEqual(resolved[2].customDefinition, localOnlyNewer)
        XCTAssertEqual(resolved[2].supersededLocalDefinitions, [localOnlyOlder])
    }

    private var sha256Hex: @Sendable (String) -> String {
        { source in SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined() }
    }

    private var makeCustom: (UUID, String, UInt8, UInt16, UInt16?, String?, Date) -> CustomOBDPIDDefinition {
        { id, account, service, pid, header, modelCode, updatedAt in
            let definition = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
                service: service, pid: pid, header: header, responseHeader: header.map { $0 + 8 },
                vehicleModelCode: modelCode, requiredByteCount: 1, formula: "A - 40", unit: "°C",
                minimumValue: -40, maximumValue: 215
            )
            return CustomOBDPIDDefinition(
                id: id, accountIdentifier: account, definition: definition,
                displayName: "Custom \(pid)", notes: "Bench checked",
                sampleHexPayload: [0x50], isDraft: false, updatedAt: updatedAt
            )
        }
    }

    private var makeOutbox: (String, UUID?, CommunityPIDOutboxKind, String?, Data, CommunityPIDOutboxStatus, Int, Date) -> CommunityPIDOutboxEntry {
        { account, customPIDID, kind, recordName, payload, status, retryCount, createdAt in
            let id = UUID()
            return CommunityPIDOutboxEntry(
                id: id, accountIdentifier: account, customPIDID: customPIDID, kind: kind,
                submissionDigest: "dig-\(id.uuidString)",
                recordName: recordName ?? "\(kind == .submission ? "csub" : "prep")-\(id.uuidString.lowercased())",
                payloadData: payload, status: status, retryCount: retryCount,
                createdAt: createdAt, updatedAt: createdAt
            )
        }
    }
}
