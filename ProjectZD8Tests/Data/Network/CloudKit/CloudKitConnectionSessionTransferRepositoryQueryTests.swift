import CloudKit
import CryptoKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CloudKitConnectionSessionTransferRepository` の `CloudKitPrivateRecordStore` 委譲・`unknownItem` 耐性・`desiredKeys` を検証します。
@MainActor
final class CloudKitConnectionSessionTransferRepositoryQueryTests: XCTestCase {
    private static let account = "account-alpha"
    private static let fingerprint = sha256(Data(account.utf8))

    /// 1 ページ目 `unknownItem` 時は `downloadMetadata` / `downloadTransferManifests` / `deletedSessionIDs` / `deleteAll` が空で成功します。
    ///
    /// 責務: `CKDatabasePrivateRecordStore` 注入経路を通じて未作成レコード種別エラーが空結果へフォールバックすることを確認します。
    func testQueriesReturnEmptyWhenFirstPageThrowsUnknownItem() async throws {
        var queriedTypes: [String] = []
        var queriedDesiredKeys: [[CKRecord.FieldKey]?] = []
        let store = CKDatabasePrivateRecordStore(
            queryExecutor: CKDatabasePrivateRecordStore.QueryExecutor(
                fetchFirstPage: { query, desiredKeys in
                    queriedTypes.append(query.recordType)
                    queriedDesiredKeys.append(desiredKeys)
                    throw CKError(.unknownItem)
                },
                fetchNextPage: { _, _ in ([], nil) }
            )
        )
        let repository = CloudKitConnectionSessionTransferRepository(recordStore: store)

        let metadata = try await repository.downloadMetadata(for: Self.account)
        let manifests = try await repository.downloadTransferManifests(for: Self.account)
        let deleted = try await repository.deletedSessionIDs(for: Self.account)
        try await repository.deleteAll(for: Self.account)

        XCTAssertTrue(metadata.isEmpty)
        XCTAssertTrue(manifests.isEmpty)
        XCTAssertTrue(deleted.isEmpty)
        XCTAssertEqual(
            queriedTypes,
            [
                "ConnectionSessionMetadata",
                "ConnectionSessionRawLog",
                "ConnectionSessionDeletion",
                "ConnectionSessionRawLog",
                "ConnectionSessionMacReceipt",
                "ConnectionSessionDeletion",
                "ConnectionSessionMetadata"
            ]
        )
        for desiredKeys in queriedDesiredKeys {
            let keys = try XCTUnwrap(desiredKeys)
            XCTAssertFalse(keys.contains("payloadAsset"))
        }
    }

    /// 複数ページ継続取得時に `desiredKeys` が全ページへ渡り、`downloadMetadata` と `downloadTransferManifests` が統合します。
    ///
    /// 責務: 2 ページ目以降の `desiredKeys` 引き継ぎ、将来版スキップ、および複数ページ分の概要・Manifest 復元を確認します。
    func testDownloadMetadataAndManifestsPaginateWithDesiredKeysAndSkipOtherFormatVersions() async throws {
        let s1 = ConnectionSessionID()
        let s2 = ConnectionSessionID()
        let futureID = ConnectionSessionID()
        let r1 = try makeMetadataRecord(sessionID: s1, digest: "digest-1", formatVersion: 2)
        let r2 = try makeMetadataRecord(sessionID: s2, digest: "digest-2", formatVersion: 2)
        let rFuture = try makeMetadataRecord(sessionID: futureID, digest: "digest-future", formatVersion: 99)

        let t1 = makeManifestRecord(sessionID: s1, digest: "digest-1", formatVersion: 2)
        let t2 = makeManifestRecord(sessionID: s2, digest: "digest-2", formatVersion: 2)

        var metadataDesiredKeys: [[CKRecord.FieldKey]?] = []
        let store = CKDatabasePrivateRecordStore(
            queryExecutor: CKDatabasePrivateRecordStore.QueryExecutor(
                fetchFirstPage: { query, desiredKeys in
                    if query.recordType == "ConnectionSessionMetadata" {
                        metadataDesiredKeys.append(desiredKeys)
                        return ([(r1.recordID, .success(r1))], .stub("meta-page-2"))
                    }
                    return ([(t1.recordID, .success(t1))], .stub("raw-page-2"))
                },
                fetchNextPage: { cursor, desiredKeys in
                    guard case let .stub(token) = cursor else { return ([], nil) }
                    if token == "meta-page-2" {
                        metadataDesiredKeys.append(desiredKeys)
                        return ([(r2.recordID, .success(r2)), (rFuture.recordID, .success(rFuture))], nil)
                    }
                    return ([(t2.recordID, .success(t2))], nil)
                }
            )
        )
        let repository = CloudKitConnectionSessionTransferRepository(recordStore: store)

        let metadata = try await repository.downloadMetadata(for: Self.account)
        let manifests = try await repository.downloadTransferManifests(for: Self.account)

        XCTAssertEqual(Set(metadata.map(\.session.id)), [s1, s2])
        XCTAssertEqual(manifests, [s1: "digest-1", s2: "digest-2"])
        XCTAssertEqual(metadataDesiredKeys.count, 2)
        XCTAssertEqual(metadataDesiredKeys[0], metadataDesiredKeys[1])
        XCTAssertFalse((metadataDesiredKeys[0] ?? []).contains("payloadAsset"))
    }

    /// `deletedSessionIDs` と `deleteAll` が `InMemoryCloudKitPrivateRecordStore` へ最小 `desiredKeys` で委譲されます。
    ///
    /// 責務: 削除マーカーの UUID 復元、不正 UUID での `.integrityConflict` 送出、および `deleteAll` が `payloadAsset` を要求しないことを確認します。
    func testDeletedSessionIDsAndDeleteAllUseMinimalDesiredKeys() async throws {
        let store = InMemoryCloudKitPrivateRecordStore()
        let repository = CloudKitConnectionSessionTransferRepository(recordStore: store)
        let s1 = ConnectionSessionID()
        let deletionRecord = CKRecord(
            recordType: "ConnectionSessionDeletion",
            recordID: CKRecord.ID(recordName: "deleted-1")
        )
        deletionRecord["accountFingerprint"] = Self.fingerprint
        deletionRecord["sessionID"] = s1.rawValue.uuidString.lowercased()
        store.seed(deletionRecord)

        let deleted = try await repository.deletedSessionIDs(for: Self.account)
        XCTAssertEqual(deleted, [s1])
        XCTAssertEqual(store.queryDesiredKeysHistory.last ?? nil, ["sessionID"])

        deletionRecord["sessionID"] = "invalid-uuid"
        store.seed(deletionRecord)
        do {
            _ = try await repository.deletedSessionIDs(for: Self.account)
            XCTFail("integrityConflict が送出されるべきです")
        } catch let error as ConnectionSessionRepositoryError {
            XCTAssertEqual(error, .integrityConflict)
        }

        let emptyStore = InMemoryCloudKitPrivateRecordStore()
        let emptyRepository = CloudKitConnectionSessionTransferRepository(recordStore: emptyStore)
        try await emptyRepository.deleteAll(for: Self.account)
        XCTAssertEqual(emptyStore.queries.map(\.type), [
            "ConnectionSessionRawLog",
            "ConnectionSessionMacReceipt",
            "ConnectionSessionDeletion",
            "ConnectionSessionMetadata"
        ])
        for keys in emptyStore.queryDesiredKeysHistory {
            XCTAssertEqual(keys, ["accountFingerprint"])
        }
    }

    private func makeMetadataRecord(
        sessionID: ConnectionSessionID,
        digest: String,
        formatVersion: Int64
    ) throws -> CKRecord {
        var session = ConnectionSession(
            id: sessionID,
            accountIdentifier: Self.account,
            startedAt: Date(timeIntervalSince1970: 1_000)
        )
        session.endedAt = Date(timeIntervalSince1970: 1_100)
        session.endReason = .userDisconnected
        let metadata = ConnectionSessionCloudMetadata(session: session, manifestDigest: digest)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .millisecondsSince1970

        let record = CKRecord(
            recordType: "ConnectionSessionMetadata",
            recordID: CKRecord.ID(recordName: "meta-\(sessionID.rawValue.uuidString.lowercased())")
        )
        record["accountFingerprint"] = Self.fingerprint
        record["sessionID"] = sessionID.rawValue.uuidString.lowercased()
        record["manifestDigest"] = digest
        record["payloadFormatVersion"] = NSNumber(value: formatVersion)
        record["metadataData"] = try encoder.encode(metadata)
        return record
    }

    private func makeManifestRecord(
        sessionID: ConnectionSessionID,
        digest: String,
        formatVersion: Int64
    ) -> CKRecord {
        let record = CKRecord(
            recordType: "ConnectionSessionRawLog",
            recordID: CKRecord.ID(recordName: "raw-\(sessionID.rawValue.uuidString.lowercased())")
        )
        record["accountFingerprint"] = Self.fingerprint
        record["sessionID"] = sessionID.rawValue.uuidString.lowercased()
        record["manifestDigest"] = digest
        record["payloadFormatVersion"] = NSNumber(value: formatVersion)
        return record
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
