import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CKDatabasePrivateRecordStore` の `unknownItem` 耐性、カーソル継続 `desiredKeys` 引き継ぎ、ページ上限を検証します。
@MainActor
final class CKDatabasePrivateRecordStoreTests: XCTestCase {
    /// 1 ページ目で `CKError.unknownItem` が発生した場合、空配列を返します。
    ///
    /// 責務: スキーマ未反映時などの 1 ページ目 `unknownItem` が空結果として扱われ、2 ページ目は呼ばれないことを確認します。
    func testRecordsReturnsEmptyArrayOnFirstPageUnknownItem() async throws {
        var nextPageCalled = false
        let store = CKDatabasePrivateRecordStore(
            queryExecutor: CKDatabasePrivateRecordStore.QueryExecutor(
                fetchFirstPage: { _, _ in
                    throw CKError(.unknownItem)
                },
                fetchNextPage: { _, _ in
                    nextPageCalled = true
                    return ([], nil)
                }
            )
        )

        let records = try await store.records(
            ofType: "ConnectionSessionMetadata",
            whereField: "accountFingerprint",
            equals: "fp-1",
            desiredKeys: ["sessionID"]
        )

        XCTAssertTrue(records.isEmpty)
        XCTAssertFalse(nextPageCalled)
    }

    /// 1 ページ目の `unknownItem` 以外のエラーは包まず送出します。
    ///
    /// 責務: `.networkFailure` 等がサイレントに空配列へ潰されないことを確認します。
    func testRecordsPropagatesNonUnknownItemErrorOnFirstPage() async {
        let store = CKDatabasePrivateRecordStore(
            queryExecutor: CKDatabasePrivateRecordStore.QueryExecutor(
                fetchFirstPage: { _, _ in
                    throw CKError(.networkFailure)
                },
                fetchNextPage: { _, _ in ([], nil) }
            )
        )

        do {
            _ = try await store.records(
                ofType: "ConnectionSessionMetadata",
                whereField: "accountFingerprint",
                equals: "fp-1",
                desiredKeys: nil
            )
            XCTFail("networkFailure が送出されるべきです")
        } catch let error as CKError {
            XCTAssertEqual(error.code, .networkFailure)
        } catch {
            XCTFail("想定外のエラー種別です: \(error)")
        }
    }

    /// 複数ページ継続時に `desiredKeys` とカーソルが後続ページへ引き継がれます。
    ///
    /// 責務: 1 ページ目・2 ページ目・3 ページ目すべてに同じ `desiredKeys` が渡り、全レコードが順に結合されることを確認します。
    func testRecordsPropagatesDesiredKeysAcrossCursorPages() async throws {
        var recordedDesiredKeys: [[CKRecord.FieldKey]?] = []
        var recordedCursors: [String] = []
        let r1 = makeRecord(name: "r1")
        let r2 = makeRecord(name: "r2")
        let r3 = makeRecord(name: "r3")

        let store = CKDatabasePrivateRecordStore(
            queryExecutor: CKDatabasePrivateRecordStore.QueryExecutor(
                fetchFirstPage: { query, desiredKeys in
                    XCTAssertEqual(query.recordType, "ConnectionSessionRawLog")
                    recordedDesiredKeys.append(desiredKeys)
                    return ([(r1.recordID, .success(r1))], .stub("cursor-2"))
                },
                fetchNextPage: { cursor, desiredKeys in
                    recordedDesiredKeys.append(desiredKeys)
                    guard case let .stub(token) = cursor else {
                        return ([], nil)
                    }
                    recordedCursors.append(token)
                    if token == "cursor-2" {
                        return ([(r2.recordID, .success(r2))], .stub("cursor-3"))
                    }
                    return ([(r3.recordID, .success(r3))], nil)
                }
            )
        )

        let desired = ["sessionID", "manifestDigest"]
        let records = try await store.records(
            ofType: "ConnectionSessionRawLog",
            whereField: "accountFingerprint",
            equals: "fp-1",
            desiredKeys: desired
        )

        XCTAssertEqual(records.map(\.recordID.recordName), ["r1", "r2", "r3"])
        XCTAssertEqual(recordedCursors, ["cursor-2", "cursor-3"])
        XCTAssertEqual(recordedDesiredKeys, [desired, desired, desired])
    }

    /// 2 ページ目の `unknownItem` および個別レコード失敗は空に潰さず送出します。
    ///
    /// 責務: 2 ページ目 `unknownItem` と `matchResults` 内の個別エラーがそのまま投げられることを確認します。
    func testRecordsThrowsOnSecondPageUnknownItemAndPerRecordFailure() async {
        let r1 = makeRecord(name: "r1")
        let secondPageUnknownStore = CKDatabasePrivateRecordStore(
            queryExecutor: CKDatabasePrivateRecordStore.QueryExecutor(
                fetchFirstPage: { _, _ in ([(r1.recordID, .success(r1))], .stub("c2")) },
                fetchNextPage: { _, _ in throw CKError(.unknownItem) }
            )
        )
        do {
            _ = try await secondPageUnknownStore.records(
                ofType: "ConnectionSessionMetadata",
                whereField: "accountFingerprint",
                equals: "fp-1",
                desiredKeys: nil
            )
            XCTFail("2 ページ目の unknownItem は送出されるべきです")
        } catch let error as CKError {
            XCTAssertEqual(error.code, .unknownItem)
        } catch {
            XCTFail("想定外のエラーです: \(error)")
        }

        let failingID = CKRecord.ID(recordName: "broken")
        let perRecordFailureStore = CKDatabasePrivateRecordStore(
            queryExecutor: CKDatabasePrivateRecordStore.QueryExecutor(
                fetchFirstPage: { _, _ in
                    ([(failingID, .failure(CKError(.assetFileNotFound)))], nil)
                },
                fetchNextPage: { _, _ in ([], nil) }
            )
        )
        do {
            _ = try await perRecordFailureStore.records(
                ofType: "ConnectionSessionRawLog",
                whereField: "accountFingerprint",
                equals: "fp-1",
                desiredKeys: nil
            )
            XCTFail("個別レコード失敗は送出されるべきです")
        } catch let error as CKError {
            XCTAssertEqual(error.code, .assetFileNotFound)
        } catch {
            XCTFail("想定外のエラーです: \(error)")
        }
    }

    /// ページ数が `maximumQueryPageCount` を超えて継続する場合は `.invalidState` で終了します。
    ///
    /// 責務: 無限カーソル循環時に 1,000 ページ上限で停止してエラー送出することを確認します。
    func testRecordsThrowsInvalidStateWhenPageCountExceedsMaximum() async {
        let record = makeRecord(name: "loop")
        var pageFetchCount = 0
        let store = CKDatabasePrivateRecordStore(
            queryExecutor: CKDatabasePrivateRecordStore.QueryExecutor(
                fetchFirstPage: { _, _ in
                    pageFetchCount += 1
                    return ([(record.recordID, .success(record))], .stub("next"))
                },
                fetchNextPage: { _, _ in
                    pageFetchCount += 1
                    return ([(record.recordID, .success(record))], .stub("next"))
                }
            )
        )

        do {
            _ = try await store.records(
                ofType: "ConnectionSessionMetadata",
                whereField: "accountFingerprint",
                equals: "fp-1",
                desiredKeys: ["sessionID"]
            )
            XCTFail("上限超過エラーが送出されるべきです")
        } catch let error as ConnectionSessionRepositoryError {
            XCTAssertEqual(error, .invalidState)
            XCTAssertEqual(pageFetchCount, CKDatabasePrivateRecordStore.maximumQueryPageCount)
        } catch {
            XCTFail("想定外のエラーです: \(error)")
        }
    }

    private func makeRecord(name: String) -> CKRecord {
        CKRecord(recordType: "ConnectionSessionMetadata", recordID: CKRecord.ID(recordName: name))
    }
}
