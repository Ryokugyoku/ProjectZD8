import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBCommunityPIDCacheRepository` と `UnavailableCommunityPIDCacheRepository` を検証します。
@MainActor
final class GRDBCommunityPIDCacheRepositoryTests: XCTestCase {
    private let accountA = "account-a"
    private let accountB = "account-b"

    /// コミュニティ投稿TTLキャッシュの保存・正規化検索・再保存置換・期限切れ自動掃除を検証します。
    ///
    /// 責務: 有効期限内キャッシュの復元、`expiresAt <= referenceNow` 境界での失効掃除、および空識別子ガードを確認します。
    func testSubmissionCacheSaveLookupExpirationAndValidation() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let fetchedAt = Date(timeIntervalSince1970: 1_000)
        let expiresAt = Date(timeIntervalSince1970: 4_600)

        let older = makeSubmission(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            modelCode: "ZD8",
            submittedAt: fetchedAt.addingTimeInterval(-100)
        )
        let newer = makeSubmission(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!,
            modelCode: "ZD8",
            submittedAt: fetchedAt
        )
        let otherAccountSub = makeSubmission(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000003")!,
            modelCode: "ZD8",
            submittedAt: fetchedAt
        )

        XCTAssertNil(try repository.cachedSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: accountA, referenceNow: fetchedAt))
        XCTAssertNil(try repository.cachedSubmissions(forVehicleModelCode: "", accountIdentifier: accountA, referenceNow: fetchedAt))
        XCTAssertNil(try repository.cachedSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: "", referenceNow: fetchedAt))

        try repository.saveCachedSubmissions(
            [older, newer],
            forVehicleModelCode: " zd8 ",
            accountIdentifier: accountA,
            fetchedAt: fetchedAt,
            expiresAt: expiresAt
        )
        try repository.saveCachedSubmissions(
            [otherAccountSub],
            forVehicleModelCode: "ZD8",
            accountIdentifier: accountB,
            fetchedAt: fetchedAt,
            expiresAt: expiresAt
        )

        let hit = try repository.cachedSubmissions(
            forVehicleModelCode: "zd8",
            accountIdentifier: accountA,
            referenceNow: expiresAt.addingTimeInterval(-1)
        )
        XCTAssertEqual(hit?.map(\.id), [newer.id, older.id])

        XCTAssertNil(try repository.cachedSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: accountA, referenceNow: expiresAt))
        let countAfterPurgeA = try countCacheRows(queue, account: accountA)
        let countB = try countCacheRows(queue, account: accountB)
        XCTAssertEqual(countAfterPurgeA, 0)
        XCTAssertEqual(countB, 1)

        XCTAssertThrowsError(
            try repository.saveCachedSubmissions([], forVehicleModelCode: "ZD8", accountIdentifier: "", fetchedAt: fetchedAt, expiresAt: expiresAt)
        )
        XCTAssertThrowsError(
            try repository.saveCachedSubmissions([], forVehicleModelCode: "  ", accountIdentifier: accountA, fetchedAt: fetchedAt, expiresAt: expiresAt)
        )
    }

    /// 信頼性報告TTLキャッシュの保存・置換・部分期限切れ掃除・検証エラーを検証します。
    ///
    /// 責務: `definitionKey` 単位キャッシュのソート順・部分失効掃除および不正JSON復号エラーを確認します。
    func testReliabilityReportCacheSaveLookupPartialExpirationAndCorruptDecode() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let fetchedAt = Date(timeIntervalSince1970: 2_000)
        let expiresAt = Date(timeIntervalSince1970: 5_000)
        let defKey = "s34-p4137-h1968-mZD8-tANY-yf-1-yt-1-v"

        let report1 = makeReport(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000011")!,
            defKey: defKey,
            reportedAt: fetchedAt.addingTimeInterval(-50)
        )
        let report2 = makeReport(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000012")!,
            defKey: defKey,
            reportedAt: fetchedAt
        )

        XCTAssertNil(try repository.cachedReliabilityReports(forDefinitionKey: "", accountIdentifier: accountA, referenceNow: fetchedAt))
        XCTAssertNil(try repository.cachedReliabilityReports(forDefinitionKey: defKey, accountIdentifier: "", referenceNow: fetchedAt))

        try repository.saveCachedReliabilityReports(
            [report1, report2],
            forDefinitionKey: defKey,
            vehicleModelCode: "ZD8",
            accountIdentifier: accountA,
            fetchedAt: fetchedAt,
            expiresAt: expiresAt
        )

        try queue.write { database in
            try database.execute(
                sql: "UPDATE pid_reliability_cache SET expiresAt = ? WHERE recordName = ?",
                arguments: [fetchedAt.addingTimeInterval(100), report1.recordName]
            )
        }

        let partial = try repository.cachedReliabilityReports(
            forDefinitionKey: defKey,
            accountIdentifier: accountA,
            referenceNow: fetchedAt.addingTimeInterval(200)
        )
        XCTAssertEqual(partial?.map(\.id), [report2.id])
        XCTAssertEqual(try countCacheRows(queue, account: accountA), 1)

        XCTAssertThrowsError(
            try repository.saveCachedReliabilityReports(
                [],
                forDefinitionKey: defKey,
                vehicleModelCode: "ZD8",
                accountIdentifier: "",
                fetchedAt: fetchedAt,
                expiresAt: expiresAt
            )
        )
        XCTAssertThrowsError(
            try repository.saveCachedReliabilityReports(
                [],
                forDefinitionKey: "",
                vehicleModelCode: "ZD8",
                accountIdentifier: accountA,
                fetchedAt: fetchedAt,
                expiresAt: expiresAt
            )
        )

        try queue.write { database in
            try database.execute(
                sql: "UPDATE pid_reliability_cache SET payloadData = ? WHERE recordName = ?",
                arguments: [Data("invalid-json".utf8), report2.recordName]
            )
        }
        XCTAssertThrowsError(
            try repository.cachedReliabilityReports(forDefinitionKey: defKey, accountIdentifier: accountA, referenceNow: fetchedAt)
        )
    }

    /// アウトボックスの登録・条件取得・状態遷移・待機キャンセルのライフサイクルを検証します。
    ///
    /// 責務: 入力検証、`queued`/`failed` フィルタ、`kind`/`since` 絞り込み、状態遷移およびキャンセル制限を確認します。
    func testOutboxEnqueueQueryStatusTransitionsAndCancel() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)
        let t3 = Date(timeIntervalSince1970: 3_000)

        let subEntry = makeOutboxEntry(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000021")!,
            account: accountA,
            customPIDID: UUID(),
            kind: .submission,
            status: .queued,
            createdAt: t1
        )
        let repEntry = makeOutboxEntry(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000022")!,
            account: accountA,
            customPIDID: nil,
            kind: .report,
            status: .failed,
            retryCount: 1,
            lastError: "offline",
            createdAt: t2
        )
        let uploadingEntry = makeOutboxEntry(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000023")!,
            account: accountA,
            customPIDID: nil,
            kind: .report,
            status: .uploading,
            createdAt: t3
        )
        let otherAccountEntry = makeOutboxEntry(
            id: UUID(uuidString: "40000000-0000-0000-0000-000000000024")!,
            account: accountB,
            customPIDID: nil,
            kind: .report,
            status: .queued,
            createdAt: t1
        )

        try repository.enqueueOutboxEntry(subEntry)
        try repository.enqueueOutboxEntry(repEntry)
        try repository.enqueueOutboxEntry(uploadingEntry)
        try repository.enqueueOutboxEntry(otherAccountEntry)

        XCTAssertEqual(try repository.pendingOutboxEntries(for: accountA).map(\.id), [subEntry.id, repEntry.id])
        XCTAssertEqual(try repository.pendingOutboxEntries(for: ""), [])
        XCTAssertEqual(try repository.outboxEntries(for: "", kind: nil, since: nil), [])
        XCTAssertEqual(try repository.outboxEntries(for: accountA, kind: .submission, since: nil).map(\.id), [subEntry.id])
        XCTAssertEqual(try repository.outboxEntries(for: accountA, kind: .report, since: t2).map(\.id), [repEntry.id, uploadingEntry.id])

        try repository.updateOutboxStatus(
            id: subEntry.id,
            for: accountA,
            status: .sent,
            retryCount: 0,
            lastError: nil,
            updatedAt: t3
        )
        XCTAssertEqual(try repository.pendingOutboxEntries(for: accountA).map(\.id), [repEntry.id])

        try repository.cancelQueuedOutboxEntry(id: repEntry.id, for: accountA)
        try repository.cancelQueuedOutboxEntry(id: subEntry.id, for: accountA)
        try repository.cancelQueuedOutboxEntry(id: uploadingEntry.id, for: accountA)

        let remainingIDs = try repository.outboxEntries(for: accountA, kind: nil, since: nil).map(\.id)
        XCTAssertEqual(remainingIDs, [subEntry.id, uploadingEntry.id])
        XCTAssertEqual(try repository.outboxEntries(for: accountB, kind: nil, since: nil).map(\.id), [otherAccountEntry.id])
    }

    /// アウトボックス入力異常系と `.uploading` スタック復旧を検証します。
    ///
    /// 責務: 空文字・投稿 `customPIDID` 欠落・負リトライ拒否および `recoverStuckUploadingEntries` の対象限定復旧を確認します。
    func testOutboxValidationAndRecoverStuckUploadingEntries() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)

        let invalidSub = makeOutboxEntry(
            account: accountA,
            customPIDID: nil,
            kind: .submission,
            status: .queued,
            createdAt: t1
        )
        let emptyAccount = makeOutboxEntry(account: "", customPIDID: nil, kind: .report, status: .queued, createdAt: t1)
        XCTAssertThrowsError(try repository.enqueueOutboxEntry(invalidSub))
        XCTAssertThrowsError(try repository.enqueueOutboxEntry(emptyAccount))

        let stuckA = makeOutboxEntry(
            id: UUID(uuidString: "10000000-0000-0000-0000-000000000031")!,
            account: accountA,
            customPIDID: nil,
            kind: .report,
            status: .uploading,
            createdAt: t1
        )
        let failedA = makeOutboxEntry(
            id: UUID(uuidString: "20000000-0000-0000-0000-000000000032")!,
            account: accountA,
            customPIDID: nil,
            kind: .report,
            status: .failed,
            createdAt: t1
        )
        let stuckB = makeOutboxEntry(
            id: UUID(uuidString: "30000000-0000-0000-0000-000000000033")!,
            account: accountB,
            customPIDID: nil,
            kind: .report,
            status: .uploading,
            createdAt: t1
        )
        try repository.enqueueOutboxEntry(stuckA)
        try repository.enqueueOutboxEntry(failedA)
        try repository.enqueueOutboxEntry(stuckB)

        XCTAssertThrowsError(try repository.recoverStuckUploadingEntries(for: "", updatedAt: t2))
        XCTAssertThrowsError(try repository.cancelQueuedOutboxEntry(id: stuckA.id, for: ""))
        XCTAssertThrowsError(
            try repository.updateOutboxStatus(id: stuckA.id, for: accountA, status: .failed, retryCount: -1, lastError: "e", updatedAt: t2)
        )
        XCTAssertThrowsError(
            try repository.updateOutboxStatus(id: UUID(), for: accountA, status: .sent, retryCount: 0, lastError: nil, updatedAt: t2)
        )

        try repository.recoverStuckUploadingEntries(for: accountA, updatedAt: t2)
        let recovered = try repository.outboxEntries(for: accountA, kind: nil, since: nil)
        XCTAssertEqual(recovered.first { $0.id == stuckA.id }?.status, .queued)
        XCTAssertEqual(recovered.first { $0.id == stuckA.id }?.updatedAt, t2)
        XCTAssertEqual(recovered.first { $0.id == failedA.id }?.status, .failed)
        XCTAssertEqual(try repository.outboxEntries(for: accountB, kind: nil, since: nil).first?.status, .uploading)
    }

    /// アカウント全消去と破損アウトボックス行の復号エラーを検証します。
    ///
    /// 責務: `deleteAll(for:)` によるキャッシュ/アウトボックス完全消去、他アカウント保全、および不正UUID検出を確認します。
    func testAccountErasureAndCorruptOutboxDecode() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let t1 = Date(timeIntervalSince1970: 1_000)
        let t2 = Date(timeIntervalSince1970: 2_000)

        try repository.enqueueOutboxEntry(
            makeOutboxEntry(account: accountA, customPIDID: nil, kind: .report, status: .queued, createdAt: t1)
        )
        try repository.enqueueOutboxEntry(
            makeOutboxEntry(account: accountB, customPIDID: nil, kind: .report, status: .queued, createdAt: t1)
        )
        try repository.saveCachedSubmissions(
            [makeSubmission(modelCode: "ZD8", submittedAt: t1)],
            forVehicleModelCode: "ZD8",
            accountIdentifier: accountA,
            fetchedAt: t1,
            expiresAt: t2.addingTimeInterval(100)
        )
        try repository.saveCachedSubmissions(
            [makeSubmission(modelCode: "ZD8", submittedAt: t1)],
            forVehicleModelCode: "ZD8",
            accountIdentifier: accountB,
            fetchedAt: t1,
            expiresAt: t2.addingTimeInterval(100)
        )

        try repository.deleteAll(for: "")
        try repository.deleteAll(for: accountA)
        XCTAssertEqual(try repository.outboxEntries(for: accountA, kind: nil, since: nil), [])
        XCTAssertEqual(try countCacheRows(queue, account: accountA), 0)
        XCTAssertEqual(try repository.outboxEntries(for: accountB, kind: nil, since: nil).count, 1)
        XCTAssertEqual(try countCacheRows(queue, account: accountB), 1)

        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO community_pid_submission_outbox (
                        id, accountIdentifier, customPIDID, kind, submissionDigest, recordName,
                        payloadData, status, retryCount, createdAt, updatedAt
                    ) VALUES ('bad-uuid', ?, NULL, 'report', 'd', 'r', ?, 'queued', 0, ?, ?)
                    """,
                arguments: [accountA, Data(), t1, t1]
            )
        }
        XCTAssertThrowsError(try repository.pendingOutboxEntries(for: accountA))
    }

    /// `UnavailableCommunityPIDCacheRepository` の全メソッドが明示的エラーを返すことを検証します。
    ///
    /// 責務: DB準備失敗時の代替境界が擬似成功せず全11メソッドでエラーを送出することを確認します。
    func testUnavailableRepositoryThrowsOnAllOperations() {
        let repository = UnavailableCommunityPIDCacheRepository()
        let now = Date(timeIntervalSince1970: 100)
        let entry = makeOutboxEntry(account: accountA, customPIDID: nil, kind: .report, status: .queued, createdAt: now)

        XCTAssertThrowsError(try repository.cachedSubmissions(forVehicleModelCode: "ZD8", accountIdentifier: accountA, referenceNow: now))
        XCTAssertThrowsError(try repository.saveCachedSubmissions([], forVehicleModelCode: "ZD8", accountIdentifier: accountA, fetchedAt: now, expiresAt: now))
        XCTAssertThrowsError(try repository.cachedReliabilityReports(forDefinitionKey: "k", accountIdentifier: accountA, referenceNow: now))
        XCTAssertThrowsError(
            try repository.saveCachedReliabilityReports(
                [],
                forDefinitionKey: "k",
                vehicleModelCode: "ZD8",
                accountIdentifier: accountA,
                fetchedAt: now,
                expiresAt: now
            )
        )
        XCTAssertThrowsError(try repository.enqueueOutboxEntry(entry))
        XCTAssertThrowsError(try repository.pendingOutboxEntries(for: accountA))
        XCTAssertThrowsError(try repository.outboxEntries(for: accountA, kind: nil, since: nil))
        XCTAssertThrowsError(try repository.updateOutboxStatus(id: entry.id, for: accountA, status: .sent, retryCount: 0, lastError: nil, updatedAt: now))
        XCTAssertThrowsError(try repository.cancelQueuedOutboxEntry(id: entry.id, for: accountA))
        XCTAssertThrowsError(try repository.recoverStuckUploadingEntries(for: accountA, updatedAt: now))
        XCTAssertThrowsError(try repository.deleteAll(for: accountA))
    }

    /// 指定アカウントの `pid_reliability_cache` 行数を返します。
    ///
    /// 責務: TTL掃除とアカウント全消去の実DB反映数を検証します。
    private func countCacheRows(_ queue: DatabaseQueue, account: String) throws -> Int {
        try queue.read { database in
            try Int.fetchOne(
                database,
                sql: "SELECT COUNT(*) FROM pid_reliability_cache WHERE accountIdentifier = ?",
                arguments: [account]
            ) ?? 0
        }
    }

    /// 検証用の `CommunityPIDSubmission` を生成します。
    ///
    /// 責務: キャッシュ永続化とソート検証に用いる公開投稿フィクスチャを返します。
    private func makeSubmission(
        id: UUID = UUID(),
        modelCode: String,
        submittedAt: Date
    ) -> CommunityPIDSubmission {
        let definition = OBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            vehicleModelCode: modelCode,
            nameKey: CustomOBDPIDDefinition.defaultLocalNameKey,
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            verificationStatus: .experimental,
            masterSource: .cloudkitPublic,
            sourceURI: "projectzd8://community",
            revision: 1,
            originKind: .communityApproved
        )
        return CommunityPIDSubmission(
            id: id,
            submissionDigest: "digest-\(id.uuidString.lowercased())",
            reporterFingerprint: "fp-1",
            definition: definition,
            displayName: "Community PID",
            sampleHexPayload: [0x01, 0x02],
            licenseAttestedAt: submittedAt,
            submittedAt: submittedAt
        )
    }

    /// 検証用の `CommunityPIDReliabilityReport` を生成します。
    ///
    /// 責務: 信頼性報告キャッシュ永続化に用いるテストフィクスチャを返します。
    private func makeReport(
        id: UUID = UUID(),
        defKey: String,
        reportedAt: Date
    ) -> CommunityPIDReliabilityReport {
        CommunityPIDReliabilityReport(
            id: id,
            definitionKey: defKey,
            vehicleModelCode: "ZD8",
            signal: PIDReliabilitySignal(
                reporterFingerprint: "fp-2",
                outcome: .successValid,
                hasReferenceMeterVerification: true,
                observedSampleCount: 120,
                reportedFormulaDigest: "formula-digest-1",
                reportedAt: reportedAt
            )
        )
    }

    /// 検証用の `CommunityPIDOutboxEntry` を生成します。
    ///
    /// 責務: アウトボックス各状態・種別のテストフィクスチャを返します。
    private func makeOutboxEntry(
        id: UUID = UUID(),
        account: String,
        customPIDID: UUID?,
        kind: CommunityPIDOutboxKind,
        status: CommunityPIDOutboxStatus,
        retryCount: Int = 0,
        lastError: String? = nil,
        createdAt: Date
    ) -> CommunityPIDOutboxEntry {
        let prefix = kind == .submission ? "csub-" : "prep-"
        return CommunityPIDOutboxEntry(
            id: id,
            accountIdentifier: account,
            customPIDID: customPIDID,
            kind: kind,
            submissionDigest: "digest-\(id.uuidString.lowercased())",
            recordName: "\(prefix)\(id.uuidString.lowercased())",
            payloadData: Data([0xAA, 0xBB]),
            status: status,
            retryCount: retryCount,
            lastError: lastError,
            createdAt: createdAt,
            updatedAt: createdAt
        )
    }
}
