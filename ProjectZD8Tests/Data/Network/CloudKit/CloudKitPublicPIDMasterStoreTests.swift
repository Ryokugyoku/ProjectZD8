import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CloudKitPublicPIDMasterStore` のクエリ・ページング・レート制限・受入検証と `UnavailablePublicPIDMasterRemotePort` を検証します。
@MainActor
final class CloudKitPublicPIDMasterStoreTests: XCTestCase {
    /// `recordName(forDefinitionKey:)` が決定的な `pidm-<sha256>` 形式を生成することを検証します。
    ///
    /// 責務: 同一キーで同一レコード名、異キーで別レコード名が生成されることを確認します。
    func testRecordNameGenerationIsDeterministicSHA256() {
        let sampleA = ["s34", "p4137", "h1968", "mZD8", "tANY", "yf-1", "yt-1", "v"].joined(separator: "-")
        let sampleB = ["s34", "p4306", "h1955", "mZD8", "tAT", "yf-1", "yt-1", "v"].joined(separator: "-")
        let nameA1 = CloudKitPublicPIDMasterStore.recordName(forDefinitionKey: sampleA)
        let nameA2 = CloudKitPublicPIDMasterStore.recordName(forDefinitionKey: sampleA)
        let nameB = CloudKitPublicPIDMasterStore.recordName(forDefinitionKey: sampleB)

        XCTAssertTrue(nameA1.hasPrefix("pidm-"))
        XCTAssertEqual(nameA1.count, 5 + 64)
        XCTAssertEqual(nameA1, nameA2)
        XCTAssertNotEqual(nameA1, nameB)
    }

    /// 複数ページ取得・クエリ条件・`unknownItem` 空扱い・ページ上限超過を検証します。
    ///
    /// 責務: `vehicleModelCode == %@ AND revision > %lld` の継続取得、未作成スキーマの空結果フォールバック、上限超過エラーを確認します。
    func testPaginationQueryConditionUnknownItemAndPaginationLimit() async throws {
        let rec1 = makeValidRecord(pid: 0x1029, header: 0x7B0, revision: 2)
        let rec2 = makeValidRecord(pid: 0x10D2, header: 0x7A3, revision: 3)
        var capturedPredicateFormat: String?
        let store = CloudKitPublicPIDMasterStore(
            queryExecutor: .init(
                fetchFirstPage: { query in
                    capturedPredicateFormat = query.predicate.predicateFormat
                    return ([(rec1.recordID, .success(rec1))], .stub("page-2"))
                },
                fetchNextPage: { cursor in
                    guard case .stub("page-2") = cursor else { return ([], nil) }
                    return ([(rec2.recordID, .success(rec2))], nil)
                }
            )
        )

        let result = try await store.fetchDefinitions(vehicleModelCode: " zd8 ", afterRevision: 1)
        XCTAssertEqual(capturedPredicateFormat, "vehicleModelCode == \"ZD8\" AND revision > 1")
        XCTAssertEqual(result.validDefinitions.map(\.pid), [0x1029, 0x10D2])
        XCTAssertNil(result.lowestRejectedRevision)
        XCTAssertEqual(result.rejectedCount, 0)

        let emptyInvalidCode = try await store.fetchDefinitions(vehicleModelCode: "BAD!", afterRevision: 0)
        XCTAssertTrue(emptyInvalidCode.validDefinitions.isEmpty)

        let unknownItemStore = CloudKitPublicPIDMasterStore(
            queryExecutor: .init(
                fetchFirstPage: { _ in throw CKError(.unknownItem) },
                fetchNextPage: { _ in ([], nil) }
            )
        )
        let missingSchema = try await unknownItemStore.fetchDefinitions(vehicleModelCode: "ZD8", afterRevision: 0)
        XCTAssertTrue(missingSchema.validDefinitions.isEmpty)

        let infiniteStore = CloudKitPublicPIDMasterStore(
            queryExecutor: .init(
                fetchFirstPage: { _ in ([], .stub("next")) },
                fetchNextPage: { _ in ([], .stub("next")) }
            )
        )
        do {
            _ = try await infiniteStore.fetchDefinitions(vehicleModelCode: "ZD8", afterRevision: 0)
            XCTFail("ページ上限超過時は paginationLimitExceeded を送出すべきです")
        } catch let error as PublicPIDMasterRemoteError {
            XCTAssertEqual(error, .paginationLimitExceeded)
        }
    }

    /// `CKError.requestRateLimited` と `serviceUnavailable`（`CKRetryAfter` 有無）の変換および非制限 `CKError` の透過送出を検証します。
    ///
    /// 責務: 一時制限エラーが `.rateLimited` へ写像され、`networkUnavailable` / `serverRejectedRequest` は `CKError` のまま透過することを確認します。
    func testMapsRateLimitedServiceUnavailableAndPassesThroughNonRateLimitCKErrors() async {
        let cases: [(CKError, PublicPIDMasterRemoteError?)] = [
            (
                CKError(.requestRateLimited, userInfo: [CKErrorRetryAfterKey: NSNumber(value: 45.0)]),
                .rateLimited(retryAfterSeconds: 45.0, errorCode: "ck_\(CKError.requestRateLimited.rawValue)")
            ),
            (
                CKError(.serviceUnavailable, userInfo: [CKErrorRetryAfterKey: NSNumber(value: 12.0)]),
                .rateLimited(retryAfterSeconds: 12.0, errorCode: "ck_\(CKError.serviceUnavailable.rawValue)")
            ),
            (
                CKError(.serviceUnavailable),
                .rateLimited(retryAfterSeconds: nil, errorCode: "ck_\(CKError.serviceUnavailable.rawValue)")
            ),
            (CKError(.networkUnavailable), nil),
            (CKError(.serverRejectedRequest), nil)
        ]

        for (ckError, expectedRateLimited) in cases {
            let store = CloudKitPublicPIDMasterStore(
                queryExecutor: .init(
                    fetchFirstPage: { _ in throw ckError },
                    fetchNextPage: { _ in ([], nil) }
                )
            )
            do {
                _ = try await store.fetchDefinitions(vehicleModelCode: "ZD8", afterRevision: 0)
                XCTFail("エラーを送出すべきです: \(ckError.code)")
            } catch let error as PublicPIDMasterRemoteError {
                XCTAssertEqual(error, expectedRateLimited)
            } catch let passthrough as CKError {
                XCTAssertNil(expectedRateLimited)
                XCTAssertEqual(passthrough.code, ckError.code)
            } catch {
                XCTFail("予期しないエラー種別: \(error)")
            }
        }
    }

    /// H-3・H-2：`Bool`/浮動小数/範囲外整数/必須欠落/不正enum/`isDeprecated`表現/別型式が個別破棄されることを検証します。
    ///
    /// 責務: 全パターンの不正レコードが個別に拒否され、正常レコード・`lowestRejectedRevision`・`rejectedCount` が正確に保たれることを確認します。
    func testRejectsBooleanFloatOutOfRangeMissingFieldsAndInvalidEnumRecordsIndividually() async throws {
        let validRev2 = makeValidRecord(pid: 0x1029, header: 0x7B0, revision: 2)
        let boolService = makeValidRecord(pid: 0x1030, header: 0x7B0, revision: 3)
        boolService["service"] = NSNumber(value: true)
        let floatPID = makeValidRecord(pid: 0x1031, header: 0x7B0, revision: 4)
        floatPID["pid"] = NSNumber(value: 10.5)
        let integerFloatHeader = makeValidRecord(pid: 0x1031, header: 0x7B0, revision: 5)
        integerFloatHeader["header"] = NSNumber(value: Double(1968.0))
        let outOfRangeService = makeValidRecord(pid: 0x1032, header: 0x7B0, revision: 6)
        outOfRangeService["service"] = Int64(256)
        let outOfRangeHeader = makeValidRecord(pid: 0x1033, header: 0x7B0, revision: 7)
        outOfRangeHeader["header"] = Int64(70_000)
        let missingRevision = makeValidRecord(pid: 0x1034, header: 0x7B0, revision: 8)
        missingRevision["revision"] = nil
        let emptyNameKey = makeValidRecord(pid: 0x1035, header: 0x7B0, revision: 9)
        emptyNameKey["nameKey"] = "" as CKRecordValue
        let invalidTransmission = makeValidRecord(pid: 0x1036, header: 0x7B0, revision: 10)
        invalidTransmission["transmissionType"] = "INVALID_TRANSMISSION" as CKRecordValue
        let writeService = makeValidRecord(pid: 0x1037, header: 0x7B0, revision: 11)
        writeService["service"] = Int64(0x2E)
        let stdService = makeValidRecord(pid: 0x005C, header: 0x7B0, revision: 12)
        stdService["service"] = Int64(0x01)
        let wrongModel = makeValidRecord(pid: 0x1038, header: 0x7B0, revision: 13, modelCode: "ZN8")

        let validNoDeprecated = makeValidRecord(pid: 0x10D2, header: 0x7A3, revision: 14)
        validNoDeprecated["isDeprecated"] = nil
        let validIntDeprecated = makeValidRecord(pid: 0x10E5, header: 0x7A2, revision: 15)
        validIntDeprecated["isDeprecated"] = Int64(1) as CKRecordValue

        let records = [
            validRev2, boolService, floatPID, integerFloatHeader, outOfRangeService,
            outOfRangeHeader, emptyNameKey, invalidTransmission,
            writeService, stdService, wrongModel, validNoDeprecated, validIntDeprecated
        ]
        let store = CloudKitPublicPIDMasterStore(
            queryExecutor: .init(
                fetchFirstPage: { _ in (records.map { ($0.recordID, .success($0)) }, nil) },
                fetchNextPage: { _ in ([], nil) }
            )
        )

        let result = try await store.fetchDefinitions(vehicleModelCode: "ZD8", afterRevision: 1)
        XCTAssertEqual(result.validDefinitions.map(\.pid), [0x1029, 0x10D2, 0x10E5])
        XCTAssertFalse(result.validDefinitions[1].isDeprecated)
        XCTAssertTrue(result.validDefinitions[2].isDeprecated)
        XCTAssertEqual(result.lowestRejectedRevision, 3)
        XCTAssertEqual(result.rejectedCount, 10)

        // revision 欠落レコードは candidateRevision = 0 として扱われ、同期カーソル前進を抑止すること
        let missingRevisionStore = CloudKitPublicPIDMasterStore(
            queryExecutor: .init(
                fetchFirstPage: { _ in ([missingRevision].map { ($0.recordID, .success($0)) }, nil) },
                fetchNextPage: { _ in ([], nil) }
            )
        )
        let missingResult = try await missingRevisionStore.fetchDefinitions(vehicleModelCode: "ZD8", afterRevision: 1)
        XCTAssertEqual(missingResult.rejectedCount, 1)
        XCTAssertEqual(missingResult.lowestRejectedRevision, 0)
    }

    /// `UnavailablePublicPIDMasterRemotePort` が空成功へ潰さず明示的に失敗することを検証します。
    ///
    /// 責務: Public DB 利用不能代替ポートのエラー送出を確認します。
    func testUnavailablePortAlwaysThrows() async {
        let port = UnavailablePublicPIDMasterRemotePort()
        do {
            _ = try await port.fetchDefinitions(vehicleModelCode: "ZD8", afterRevision: 0)
            XCTFail("UnavailablePublicPIDMasterRemotePort は失敗すべきです")
        } catch {
            XCTAssertEqual(String(describing: type(of: error)), "UnavailableError")
        }
    }

    private func makeValidRecord(
        pid: UInt16,
        header: UInt16,
        revision: Int,
        modelCode: String = "ZD8"
    ) -> CKRecord {
        let recordID = CKRecord.ID(recordName: "test-\(pid)-\(revision)")
        let record = CKRecord(recordType: CloudKitPublicPIDMasterStore.recordType, recordID: recordID)
        record["vehicleModelCode"] = modelCode as CKRecordValue
        record["revision"] = Int64(revision) as CKRecordValue
        record["service"] = Int64(0x22) as CKRecordValue
        record["pid"] = Int64(pid) as CKRecordValue
        record["header"] = Int64(header) as CKRecordValue
        record["responseHeader"] = Int64(header + 8) as CKRecordValue
        record["transmissionType"] = "ANY" as CKRecordValue
        record["nameKey"] = "obd.pid.zd8.test" as CKRecordValue
        record["requiredByteCount"] = Int64(2) as CKRecordValue
        record["formula"] = "s16(A, B)" as CKRecordValue
        record["unit"] = "deg" as CKRecordValue
        record["priority"] = Int64(1) as CKRecordValue
        record["pollingTier"] = "high" as CKRecordValue
        record["verificationStatus"] = "verified" as CKRecordValue
        record["isDeprecated"] = Int64(0) as CKRecordValue
        record["sourceURI"] = "projectzd8://test" as CKRecordValue
        return record
    }
}
