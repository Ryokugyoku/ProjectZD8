import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CloudKitCommunityPIDStore` の Create-only 送信・NS-1 冪等性・C-5 範囲クエリ・レート制限変換と代替ポートを検証します。
@MainActor
final class CloudKitCommunityPIDStoreTests: XCTestCase {
    private final class SendableBox<Value>: @unchecked Sendable {
        var value: Value
        init(_ value: Value) { self.value = value }
    }

    /// `submitDefinition` が `csub-<UUID>`・`reviewStatus = "pending"` 固定で構築し、同意欠落や不正テキストを拒否することを検証します。
    ///
    /// 責務: 正常送信時の正規化・必須フィールド書込みと、検証違反時に `saveRecord` を呼ばず拒否することを確認します。
    func testSubmitDefinitionBuildsPendingRecordAndRejectsInvalidInputs() async throws {
        let saveCount = SendableBox(0)
        let savedRecord = SendableBox<CKRecord?>(nil)
        let store = makeStore(saveRecord: { record in
            saveCount.value += 1
            savedRecord.value = record
            return record
        })

        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let attestedAt = Date(timeIntervalSince1970: 1_700_000_100)
        let input = makeSubmission(id: id, modelCode: " zd8 ", reviewStatus: .approved, licenseAttestedAt: attestedAt)
        let persisted = try await store.submitDefinition(input)
        XCTAssertEqual(saveCount.value, 1)
        XCTAssertEqual(persisted.recordName, "csub-11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(persisted.reviewStatus, .pending)
        XCTAssertEqual(persisted.definition.vehicleModelCode, "ZD8")
        XCTAssertEqual(savedRecord.value?["reviewStatus"] as? String, "pending")
        XCTAssertEqual(savedRecord.value?["vehicleModelCode"] as? String, "ZD8")
        XCTAssertEqual(savedRecord.value?["licenseAttestedAt"] as? Date, attestedAt)

        let invalidSubmissions: [CommunityPIDSubmission] = [
            makeSubmission(licenseAttestedAt: nil),
            makeSubmission(licenseAttestationVersion: "v0"),
            makeSubmission(recordName: "bad-\(UUID().uuidString.lowercased())"),
            makeSubmission(submissionDigest: "   "),
            makeSubmission(reporterFingerprint: " \n "),
            makeSubmission(modelCode: "BAD!"),
            makeSubmission(sourceURI: "https://obdb.org/zd8")
        ]
        for invalid in invalidSubmissions {
            do {
                _ = try await store.submitDefinition(invalid)
                XCTFail("不正投稿は拒否される必要があります: \(invalid.recordName)")
            } catch {
                XCTAssertEqual(saveCount.value, 1)
            }
        }
    }

    /// NS-1：`submitDefinition` の `serverRecordChanged` / `permissionFailure` 時に fetch 一致で冪等成功化し、不一致時は失敗することを検証します。
    ///
    /// 責務: ネットワーク再試行衝突の安全吸収と、別ダイジェスト・欠損レコード衝突時のスクワッティング防御を確認します。
    func testSubmitDefinitionHandlesNS1ServerRecordChangedIdempotencyAndMismatch() async throws {
        let id = UUID(uuidString: "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee")!
        let submission = makeSubmission(id: id, submissionDigest: "digest-expected")
        let serverRecord = makeSubmissionRecord(
            from: makeSubmission(id: id, submissionDigest: "digest-expected", reviewStatus: .approved, promotedRevision: 42)
        )

        for conflictCode in [CKError.Code.serverRecordChanged, .permissionFailure] {
            let idempotentStore = makeStore(fetchRecord: { _ in serverRecord }, saveRecord: { _ in throw CKError(conflictCode) })
            let result = try await idempotentStore.submitDefinition(submission)
            XCTAssertEqual(result.recordName, submission.recordName)
            XCTAssertEqual(result.reviewStatus, .approved)
            XCTAssertEqual(result.promotedRevision, 42)
        }

        let mismatchedRecord = makeSubmissionRecord(from: makeSubmission(id: id, submissionDigest: "digest-other"))
        let mismatchStore = makeStore(fetchRecord: { _ in mismatchedRecord }, saveRecord: { _ in throw CKError(.serverRecordChanged) })
        do {
            _ = try await mismatchStore.submitDefinition(submission)
            XCTFail("ダイジェスト不一致の衝突は失敗すべきです")
        } catch let error as CKError {
            XCTAssertEqual(error.code, .serverRecordChanged)
        }

        let missingStore = makeStore(fetchRecord: { _ in nil }, saveRecord: { _ in throw CKError(.serverRecordChanged) })
        do {
            _ = try await missingStore.submitDefinition(submission)
            XCTFail("再取得不能時は元の CKError を送出すべきです")
        } catch let error as CKError {
            XCTAssertEqual(error.code, .serverRecordChanged)
        }
    }

    /// `fetchSubmission` の正常取得・空白/不在/`unknownItem` の `nil` 返却・破損レコード拒否を検証します。
    ///
    /// 責務: 単一取得が `.notSubmitted` や UUID 不正・同意欠落を `invalidRemoteRecord` 等で拒否することを確認します。
    func testFetchSubmissionHandlesValidMissingUnknownItemAndCorruptedRecords() async throws {
        let fetchedCount = SendableBox(0)
        let targetRecord = SendableBox<CKRecord?>(nil)
        let targetError = SendableBox<Error?>(nil)
        let store = makeStore(fetchRecord: { _ in
            fetchedCount.value += 1
            if let error = targetError.value { throw error }
            return targetRecord.value
        })

        let blankResult = try await store.fetchSubmission(recordName: "  \n ")
        XCTAssertNil(blankResult)
        XCTAssertEqual(fetchedCount.value, 0)

        targetError.value = CKError(.unknownItem)
        let unknownResult = try await store.fetchSubmission(recordName: "csub-missing")
        XCTAssertNil(unknownResult)

        targetError.value = nil
        let valid = makeSubmission(id: UUID())
        targetRecord.value = makeSubmissionRecord(from: valid)
        let loaded = try await store.fetchSubmission(recordName: valid.recordName)
        XCTAssertEqual(loaded?.recordName, valid.recordName)
        XCTAssertEqual(loaded?.submissionDigest, valid.submissionDigest)

        let badUUID = makeSubmissionRecord(from: valid)
        badUUID["submissionID"] = "not-a-uuid" as CKRecordValue
        let notSubmitted = makeSubmissionRecord(from: valid)
        notSubmitted["reviewStatus"] = "notSubmitted" as CKRecordValue
        for badRecord in [badUUID, notSubmitted] {
            targetRecord.value = badRecord
            do {
                _ = try await store.fetchSubmission(recordName: valid.recordName)
                XCTFail("破損レコードは拒否されるべきです")
            } catch let error as CommunityPIDSubmissionRemoteError {
                XCTAssertEqual(error, .invalidRemoteRecord)
            }
        }
    }

    /// `fetchSubmissions` のページング・破損個別除外・`unknownItem` 空扱い・1000ページ上限超過を検証します。
    ///
    /// 責務: `vehicleModelCode` クエリ正規化・複数ページ結合・不正レコードの個別スキップ・上限エラーを確認します。
    func testFetchSubmissionsHandlesPaginationFilteringUnknownItemAndPageLimit() async throws {
        let valid1 = makeSubmissionRecord(from: makeSubmission(id: UUID(), modelCode: "ZD8"))
        let wrongModel = makeSubmissionRecord(from: makeSubmission(id: UUID(), modelCode: "ZN8"))
        let badFormula = makeSubmissionRecord(from: makeSubmission(id: UUID(), modelCode: "ZD8"))
        badFormula["formula"] = "A +" as CKRecordValue
        let valid2 = makeSubmissionRecord(from: makeSubmission(id: UUID(), modelCode: "ZD8"))
        let capturedPredicate = SendableBox<String?>(nil)

        let store = makeStore(
            fetchFirstPage: { query, _ in
                capturedPredicate.value = query.predicate.predicateFormat
                return ([(valid1.recordID, .success(valid1)), (wrongModel.recordID, .success(wrongModel))], .stub("p2"))
            },
            fetchNextPage: { cursor, _ in
                guard case .stub("p2") = cursor else { return ([], nil) }
                return ([(badFormula.recordID, .success(badFormula)), (valid2.recordID, .success(valid2))], nil)
            }
        )

        let items = try await store.fetchSubmissions(vehicleModelCode: " zd8 ")
        XCTAssertEqual(capturedPredicate.value, "vehicleModelCode == \"ZD8\"")
        XCTAssertEqual(items.map(\.recordName), [valid1.recordID.recordName, valid2.recordID.recordName])
        let invalidModelItems = try await store.fetchSubmissions(vehicleModelCode: "BAD!")
        XCTAssertTrue(invalidModelItems.isEmpty)

        let unknownStore = makeStore(fetchFirstPage: { _, _ in throw CKError(.unknownItem) })
        let unknownItems = try await unknownStore.fetchSubmissions(vehicleModelCode: "ZD8")
        XCTAssertTrue(unknownItems.isEmpty)

        let infiniteStore = makeStore(fetchFirstPage: { _, _ in ([], .stub("loop")) }, fetchNextPage: { _, _ in ([], .stub("loop")) })
        do {
            _ = try await infiniteStore.fetchSubmissions(vehicleModelCode: "ZD8")
            XCTFail("1000ページ超過は paginationLimitExceeded を送出すべきです")
        } catch let error as CommunityPIDSubmissionRemoteError {
            XCTAssertEqual(error, .paginationLimitExceeded)
        }
    }

    /// `submitReliabilityReport` と `fetchReliabilityReport` の `prep-<UUID>` 構築・NS-1 冪等性・不正入力拒否を検証します。
    ///
    /// 責務: 正常送信・衝突再試行の同値/不一致判定・不正レコード名や負サンプル数の拒否を確認します。
    func testReliabilityReportSubmitFetchAndNS1Idempotency() async throws {
        let savedRecord = SendableBox<CKRecord?>(nil)
        let store = makeStore(
            fetchRecord: { _ in savedRecord.value },
            saveRecord: { record in
                savedRecord.value = record
                return record
            }
        )

        let report = makeReport(observedSampleCount: 15, hasReferenceMeterVerification: true)
        try await store.submitReliabilityReport(report)
        XCTAssertTrue(report.recordName.hasPrefix("prep-"))
        XCTAssertEqual(savedRecord.value?["hasReferenceMeterVerification"] as? Int64, 1)
        let fetchedReport = try await store.fetchReliabilityReport(recordName: report.recordName)
        XCTAssertEqual(fetchedReport, report)

        let boolRefRecord = makeReportRecord(from: report)
        boolRefRecord["hasReferenceMeterVerification"] = NSNumber(value: true)
        savedRecord.value = boolRefRecord
        let fetchedBoolRef = try await store.fetchReliabilityReport(recordName: report.recordName)
        XCTAssertEqual(fetchedBoolRef?.signal.hasReferenceMeterVerification, true)
        savedRecord.value = makeReportRecord(from: report)

        let idempotentStore = makeStore(fetchRecord: { _ in savedRecord.value }, saveRecord: { _ in throw CKError(.serverRecordChanged) })
        try await idempotentStore.submitReliabilityReport(report)

        let conflictingReport = makeReport(id: report.id, reportedFormulaDigest: "other-digest", observedSampleCount: 15)
        do {
            try await idempotentStore.submitReliabilityReport(conflictingReport)
            XCTFail("数式ダイジェスト不一致の衝突は失敗すべきです")
        } catch let error as CKError {
            XCTAssertEqual(error.code, .serverRecordChanged)
        }

        let invalidReports: [CommunityPIDReliabilityReport] = [
            makeReport(recordName: "wrong-\(UUID().uuidString.lowercased())"),
            makeReport(definitionKey: "  "),
            makeReport(reporterFingerprint: ""),
            makeReport(reportedFormulaDigest: "\t"),
            makeReport(vehicleModelCode: "INVALID!"),
            makeReport(observedSampleCount: -1)
        ]
        for invalid in invalidReports {
            do {
                try await store.submitReliabilityReport(invalid)
                XCTFail("不正信頼性報告は拒否されるべきです")
            } catch let error as CommunityPIDSubmissionRemoteError {
                XCTAssertEqual(error, .invalidRemoteRecord)
            }
        }
    }

    /// C-5：`fetchReliabilityReports` の 365日＆`+24h` クエリ境界・200件上限・破損レコード個別除外・範囲不正空返却を検証します。
    ///
    /// 責務: `earliest <= reportedAt <= latest` クエリ、上限200キャップ、`resultsLimit` 打ち切り、型不正レコード破棄を確認します。
    func testFetchReliabilityReportsEnforcesC5WindowCapFilteringAndLimits() async throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let since = now.addingTimeInterval(-365 * 86_400)
        let until = now.addingTimeInterval(86_400)
        let capturedLimit = SendableBox<Int?>(nil)
        let capturedPredicate = SendableBox<String?>(nil)

        let rec1 = makeReportRecord(from: makeReport(reportedAt: now))
        let rec2 = makeReportRecord(from: makeReport(reportedAt: now.addingTimeInterval(-10)))
        let wrongDigest = makeReportRecord(from: makeReport(reportedFormulaDigest: "other"))
        let invalidFlag = makeReportRecord(from: makeReport())
        invalidFlag["hasReferenceMeterVerification"] = Int64(2) as CKRecordValue
        let floatSamples = makeReportRecord(from: makeReport())
        floatSamples["observedSampleCount"] = NSNumber(value: 3.5)
        let boolSamples = makeReportRecord(from: makeReport())
        boolSamples["observedSampleCount"] = NSNumber(value: true)
        let rec3 = makeReportRecord(from: makeReport(reportedAt: now.addingTimeInterval(-20)))

        let store = makeStore(
            fetchFirstPage: { query, resultsLimit in
                capturedLimit.value = resultsLimit
                capturedPredicate.value = query.predicate.predicateFormat
                let firstMatches: [(CKRecord.ID, Result<CKRecord, any Error>)] = [
                    (rec1.recordID, .success(rec1)), (wrongDigest.recordID, .success(wrongDigest)),
                    (invalidFlag.recordID, .success(invalidFlag)), (floatSamples.recordID, .success(floatSamples)),
                    (boolSamples.recordID, .success(boolSamples))
                ]
                return (firstMatches, .stub("next"))
            },
            fetchNextPage: { _, _ in ([(rec2.recordID, .success(rec2)), (rec3.recordID, .success(rec3))], nil) }
        )

        let key = "s34-p4137-h1968-mZD8-tANY-yf-1-yt-1-v"
        let capped = try await store.fetchReliabilityReports(
            definitionKey: key, reportedFormulaDigest: "formula-digest-1", since: since, until: until, limit: 500
        )
        XCTAssertEqual(capturedLimit.value, CloudKitCommunityPIDStore.maximumReliabilityReportLimit)
        XCTAssertTrue(capturedPredicate.value?.contains("reportedAt >=") == true)
        XCTAssertTrue(capturedPredicate.value?.contains("reportedAt <=") == true)
        XCTAssertEqual(capped.count, 3)

        let limited = try await store.fetchReliabilityReports(
            definitionKey: key, reportedFormulaDigest: "formula-digest-1", since: since, until: until, limit: 2
        )
        XCTAssertEqual(limited.map(\.recordName), [rec1.recordID.recordName, rec2.recordID.recordName])
        let reversedReports = try await store.fetchReliabilityReports(
            definitionKey: key, reportedFormulaDigest: "d", since: until, until: since, limit: 10
        )
        XCTAssertTrue(reversedReports.isEmpty)
        let zeroLimitReports = try await store.fetchReliabilityReports(
            definitionKey: key, reportedFormulaDigest: "d", since: since, until: until, limit: 0
        )
        XCTAssertTrue(zeroLimitReports.isEmpty)
    }

    /// `CKRetryAfter` を含む制限エラー変換と非制限 `CKError` の透過送出を検証します。
    ///
    /// 責務: `requestRateLimited` / `serviceUnavailable` の `.rateLimited` 変換と `networkUnavailable` の透過を確認します。
    func testMapsCKRetryAfterRateLimitedAndPassesThroughOtherCKErrors() async {
        let cases: [(CKError, CommunityPIDSubmissionRemoteError?)] = [
            (
                CKError(.requestRateLimited, userInfo: [CKErrorRetryAfterKey: NSNumber(value: 30.0)]),
                .rateLimited(retryAfterSeconds: 30.0, errorCode: "ck_\(CKError.requestRateLimited.rawValue)")
            ),
            (CKError(.serviceUnavailable), .rateLimited(retryAfterSeconds: nil, errorCode: "ck_\(CKError.serviceUnavailable.rawValue)")),
            (CKError(.networkUnavailable), nil)
        ]

        for (ckError, expected) in cases {
            let store = makeStore(fetchFirstPage: { _, _ in throw ckError })
            do {
                _ = try await store.fetchSubmissions(vehicleModelCode: "ZD8")
                XCTFail("エラーを送出すべきです")
            } catch let error as CommunityPIDSubmissionRemoteError {
                XCTAssertEqual(error, expected)
            } catch let passthrough as CKError {
                XCTAssertNil(expected)
                XCTAssertEqual(passthrough.code, ckError.code)
            } catch {
                XCTFail("予期しないエラー型: \(error)")
            }
        }
    }

    /// `UnavailableCommunityPIDSubmissionRemotePort` の全 6 操作が利用不能エラーを送出することを検証します。
    ///
    /// 責務: 公開DB利用不能時に空成功や無言スキップへフォールバックしないことを保証します。
    func testUnavailablePortThrowsOnAllSixOperations() async {
        let port = UnavailableCommunityPIDSubmissionRemotePort()
        let submission = makeSubmission(id: UUID())
        let report = makeReport()
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let operations: [@Sendable () async throws -> Void] = [
            { _ = try await port.submitDefinition(submission) },
            { _ = try await port.fetchSubmission(recordName: submission.recordName) },
            { _ = try await port.fetchSubmissions(vehicleModelCode: "ZD8") },
            { try await port.submitReliabilityReport(report) },
            { _ = try await port.fetchReliabilityReport(recordName: report.recordName) },
            { _ = try await port.fetchReliabilityReports(definitionKey: report.definitionKey, reportedFormulaDigest: "d", since: now, until: now, limit: 10) }
        ]

        for operation in operations {
            do {
                try await operation()
                XCTFail("UnavailableCommunityPIDSubmissionRemotePort は常に失敗する必要があります")
            } catch {
                XCTAssertEqual(String(describing: type(of: error)), "UnavailableError")
            }
        }
    }

    /// スタブ化された `CloudKitCommunityPIDStore` を生成します。
    ///
    /// 責務: テスト用 `DatabaseOperations` を差し替えたストアを構築します。
    private func makeStore(
        fetchFirstPage: @escaping @Sendable (CKQuery, Int?) async throws -> CloudKitCommunityPIDStore.QueryPage = { _, _ in ([], nil) },
        fetchNextPage: @escaping @Sendable (
            CloudKitCommunityPIDStore.QueryCursor, Int?
        ) async throws -> CloudKitCommunityPIDStore.QueryPage = { _, _ in ([], nil) },
        fetchRecord: @escaping @Sendable (CKRecord.ID) async throws -> CKRecord? = { _ in nil },
        saveRecord: @escaping @Sendable (CKRecord) async throws -> CKRecord = { $0 }
    ) -> CloudKitCommunityPIDStore {
        let ops = CloudKitCommunityPIDStore.DatabaseOperations(
            fetchFirstPage: fetchFirstPage,
            fetchNextPage: fetchNextPage,
            fetchRecord: fetchRecord,
            saveRecord: saveRecord
        )
        return CloudKitCommunityPIDStore(databaseOperations: ops)
    }

    /// テスト用の `CommunityPIDSubmission` を生成します。
    ///
    /// 責務: 検証条件やステータスを任意に上書きした投稿候補を構築します。
    private func makeSubmission(
        id: UUID = UUID(),
        recordName: String? = nil,
        submissionDigest: String = "digest-1",
        reporterFingerprint: String = "reporter-fp-1",
        modelCode: String = "ZD8",
        sourceURI: String = "https://example.com/zd8/oil",
        reviewStatus: CommunitySubmissionStatus = .pending,
        promotedRevision: Int? = nil,
        licenseAttestationVersion: String = CommunityPIDSubmission.currentLicenseAttestationVersion,
        licenseAttestedAt: Date? = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> CommunityPIDSubmission {
        let definition = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8,
            vehicleModelCode: modelCode, canonicalMetricKey: "oil_temp", category: .thermalManagement,
            transmissionType: .any, nameKey: CustomOBDPIDDefinition.defaultLocalNameKey,
            requiredByteCount: 1, formula: "A - 40", unit: "°C", minimumValue: -40, maximumValue: 215,
            pollingTier: .normal, verificationStatus: .experimental, masterSource: .cloudkitPublic,
            sourceURI: sourceURI, revision: 1, originKind: .localCustom
        )
        return CommunityPIDSubmission(
            id: id, recordName: recordName, submissionDigest: submissionDigest, reporterFingerprint: reporterFingerprint,
            definition: definition, displayName: "Oil Temp", notes: "Confirmed on dyno", sampleHexPayload: [0x64],
            licenseAttestationVersion: licenseAttestationVersion, licenseAttestedAt: licenseAttestedAt,
            reviewStatus: reviewStatus, promotedRevision: promotedRevision, submittedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
    }

    /// `CommunityPIDSubmission` からテスト用 `CKRecord` を構築します。
    ///
    /// 責務: 受信マッピング・衝突返却用の公開DB投稿レコードを生成します。
    private func makeSubmissionRecord(from submission: CommunityPIDSubmission) -> CKRecord {
        let def = submission.definition
        let record = CKRecord(recordType: CloudKitCommunityPIDStore.submissionRecordType, recordID: CKRecord.ID(recordName: submission.recordName))
        let pairs: [(String, CKRecordValue?)] = [
            ("submissionID", submission.submissionID as CKRecordValue), ("submissionDigest", submission.submissionDigest as CKRecordValue),
            ("reporterFingerprint", submission.reporterFingerprint as CKRecordValue), ("vehicleModelCode", (def.vehicleModelCode ?? "ZD8") as CKRecordValue),
            ("service", Int64(def.service) as CKRecordValue), ("pid", Int64(def.pid) as CKRecordValue),
            ("header", def.header.map { Int64($0) as CKRecordValue }), ("responseHeader", def.responseHeader.map { Int64($0) as CKRecordValue }),
            ("canonicalMetricKey", def.canonicalMetricKey as CKRecordValue?), ("category", def.category?.rawValue as CKRecordValue?),
            ("transmissionType", def.transmissionType.rawValue as CKRecordValue), ("nameKey", def.nameKey as CKRecordValue),
            ("displayName", submission.displayName as CKRecordValue), ("notes", submission.notes as CKRecordValue),
            ("requiredByteCount", def.requiredByteCount.map { Int64($0) as CKRecordValue }), ("formula", def.formula as CKRecordValue?),
            ("unit", def.unit as CKRecordValue), ("minimumValue", def.minimumValue as CKRecordValue?), ("maximumValue", def.maximumValue as CKRecordValue?),
            ("pollingTier", def.pollingTier.rawValue as CKRecordValue), ("sourceURI", def.sourceURI as CKRecordValue),
            ("sampleHexPayload", Data(submission.sampleHexPayload) as CKRecordValue),
            ("licenseAttestationVersion", submission.licenseAttestationVersion as CKRecordValue),
            ("licenseAttestedAt", submission.licenseAttestedAt as CKRecordValue?),
            ("reviewStatus", submission.reviewStatus.rawValue as CKRecordValue),
            ("promotedRevision", submission.promotedRevision.map { Int64($0) as CKRecordValue }),
            ("submittedAt", submission.submittedAt as CKRecordValue)
        ]
        for (k, v) in pairs { record[k] = v }
        return record
    }

    /// テスト用の `CommunityPIDReliabilityReport` を生成します。
    ///
    /// 責務: 信頼性報告送信・一覧取得テスト用のペイロードを構築します。
    private func makeReport(
        id: UUID = UUID(),
        recordName: String? = nil,
        definitionKey: String = "s34-p4137-h1968-mZD8-tANY-yf-1-yt-1-v",
        vehicleModelCode: String = "ZD8",
        reporterFingerprint: String = "reporter-fp-1",
        reportedFormulaDigest: String = "formula-digest-1",
        observedSampleCount: Int = 10,
        hasReferenceMeterVerification: Bool = false,
        reportedAt: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> CommunityPIDReliabilityReport {
        CommunityPIDReliabilityReport(
            id: id, recordName: recordName, definitionKey: definitionKey, vehicleModelCode: vehicleModelCode,
            signal: PIDReliabilitySignal(
                reporterFingerprint: reporterFingerprint, outcome: .successValid,
                hasReferenceMeterVerification: hasReferenceMeterVerification, observedSampleCount: observedSampleCount,
                reportedFormulaDigest: reportedFormulaDigest, reportedAt: reportedAt
            )
        )
    }

    /// `CommunityPIDReliabilityReport` からテスト用 `CKRecord` を構築します。
    ///
    /// 責務: 受信マッピング・衝突返却用の公開DB信頼性報告レコードを生成します。
    private func makeReportRecord(from report: CommunityPIDReliabilityReport) -> CKRecord {
        let record = CKRecord(recordType: CloudKitCommunityPIDStore.reportRecordType, recordID: CKRecord.ID(recordName: report.recordName))
        record["definitionKey"] = report.definitionKey as CKRecordValue
        record["vehicleModelCode"] = report.vehicleModelCode as CKRecordValue
        record["reporterFingerprint"] = report.signal.reporterFingerprint as CKRecordValue
        record["reportedFormulaDigest"] = report.signal.reportedFormulaDigest as CKRecordValue
        record["reportOutcome"] = report.signal.outcome.rawValue as CKRecordValue
        record["hasReferenceMeterVerification"] = Int64(report.signal.hasReferenceMeterVerification ? 1 : 0) as CKRecordValue
        record["observedSampleCount"] = Int64(report.signal.observedSampleCount) as CKRecordValue
        record["reportedAt"] = report.signal.reportedAt as CKRecordValue
        return record
    }
}
