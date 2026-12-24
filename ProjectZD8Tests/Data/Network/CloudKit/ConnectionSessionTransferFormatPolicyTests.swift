import CloudKit
import CryptoKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionTransferFormatPolicy` と v2/v3 ハイブリッド互換ダウンロードを検証します。
@MainActor
final class ConnectionSessionTransferFormatPolicyTests: XCTestCase {
    /// Raw ログ内容および `requiresExtendedPIDFormat` に基づき `v2` / `v3` とダウングレード防止を検証します。
    ///
    /// 責務: 16bit PID・ヘッダー・Service `0x22` が `v3`、標準のみが `v2`、メタデータ再公開時も `v3` が維持されることを確認します。
    func testFormatVersionSelectionAndDowngradePrevention() {
        let baseDate = Date(timeIntervalSince1970: 1_000)
        let stdEntry = ConnectionSessionRawLogEntry(
            sequence: 0, observedAt: baseDate, batchElapsedNanoseconds: 1,
            service: 0x01, pid: 0x0C, payload: [0x10, 0x20]
        )
        let did16Entry = ConnectionSessionRawLogEntry(
            sequence: 1, observedAt: baseDate, batchElapsedNanoseconds: 2,
            service: 0x22, pid: 0x1029, header: 0x7B0, payload: [0x00, 0x10]
        )
        let headerOnlyEntry = ConnectionSessionRawLogEntry(
            sequence: 2, observedAt: baseDate, batchElapsedNanoseconds: 3,
            service: 0x21, pid: 0x02, header: 0x7E0, payload: [0x01]
        )
        let service22LowPID = ConnectionSessionRawLogEntry(
            sequence: 3, observedAt: baseDate, batchElapsedNanoseconds: 4,
            service: 0x22, pid: 0x10, payload: [0x01]
        )

        XCTAssertFalse(ConnectionSessionTransferFormatPolicy.requiresExtendedPIDFormat(entries: [stdEntry]))
        XCTAssertTrue(ConnectionSessionTransferFormatPolicy.requiresExtendedPIDFormat(entries: [stdEntry, did16Entry]))
        XCTAssertTrue(ConnectionSessionTransferFormatPolicy.requiresExtendedPIDFormat(entries: [headerOnlyEntry]))
        XCTAssertTrue(ConnectionSessionTransferFormatPolicy.requiresExtendedPIDFormat(entries: [service22LowPID]))

        var stdSession = ConnectionSession(accountIdentifier: "acc", startedAt: baseDate)
        XCTAssertEqual(ConnectionSessionTransferFormatPolicy.payloadFormatVersion(for: stdSession), 2)
        XCTAssertEqual(
            ConnectionSessionTransferFormatPolicy.payloadFormatVersion(
                for: ConnectionSessionTransferPackage(session: stdSession, entries: [stdEntry])
            ),
            2
        )
        XCTAssertEqual(
            ConnectionSessionTransferFormatPolicy.payloadFormatVersion(
                for: ConnectionSessionTransferPackage(session: stdSession, entries: [did16Entry])
            ),
            3
        )

        stdSession.requiresExtendedPIDFormat = true
        XCTAssertEqual(ConnectionSessionTransferFormatPolicy.payloadFormatVersion(for: stdSession), 3)

        XCTAssertFalse(ConnectionSessionTransferFormatPolicy.isSupportedPayloadFormatVersion(nil))
        XCTAssertFalse(ConnectionSessionTransferFormatPolicy.isSupportedPayloadFormatVersion(1))
        XCTAssertTrue(ConnectionSessionTransferFormatPolicy.isSupportedPayloadFormatVersion(2))
        XCTAssertTrue(ConnectionSessionTransferFormatPolicy.isSupportedPayloadFormatVersion(3))
        XCTAssertFalse(ConnectionSessionTransferFormatPolicy.isSupportedPayloadFormatVersion(4))
    }

    /// `CloudKitConnectionSessionTransferRepository` が `v2`/`v3` を受理し `v4` を除外することを検証します。
    ///
    /// 責務: `v3` メタデータと `v3` Manifest が現行クライアントで復元され、未対応 `v4` がスキップされることを確認します。
    func testTransferRepositoryAcceptsV2AndV3MetadataAndManifestsWhileSkippingV4() async throws {
        let sV2 = ConnectionSessionID()
        let sV3 = ConnectionSessionID()
        let sV4 = ConnectionSessionID()
        let rV2 = try makeMetadataRecord(sessionID: sV2, digest: "d2", formatVersion: 2, extended: false)
        let rV3 = try makeMetadataRecord(sessionID: sV3, digest: "d3", formatVersion: 3, extended: true)
        let rV4 = try makeMetadataRecord(sessionID: sV4, digest: "d4", formatVersion: 4, extended: true)
        let tV3 = makeManifestRecord(sessionID: sV3, digest: "d3", formatVersion: 3)
        let tV4 = makeManifestRecord(sessionID: sV4, digest: "d4", formatVersion: 4)

        let store = CKDatabasePrivateRecordStore(
            queryExecutor: .init(
                fetchFirstPage: { query, _ in
                    if query.recordType == "ConnectionSessionMetadata" {
                        return ([
                            (rV2.recordID, .success(rV2)),
                            (rV3.recordID, .success(rV3)),
                            (rV4.recordID, .success(rV4))
                        ], nil)
                    }
                    return ([
                        (tV3.recordID, .success(tV3)),
                        (tV4.recordID, .success(tV4))
                    ], nil)
                },
                fetchNextPage: { _, _ in ([], nil) }
            )
        )
        let repo = CloudKitConnectionSessionTransferRepository(recordStore: store)
        let metadata = try await repo.downloadMetadata(for: "account-v3")
        let manifests = try await repo.downloadTransferManifests(for: "account-v3")

        XCTAssertEqual(Set(metadata.map(\.session.id)), [sV2, sV3])
        XCTAssertEqual(metadata.first { $0.session.id == sV3 }?.session.requiresExtendedPIDFormat, true)
        XCTAssertEqual(manifests, [sV3: "d3"])
    }

    private func makeMetadataRecord(
        sessionID: ConnectionSessionID,
        digest: String,
        formatVersion: Int64,
        extended: Bool
    ) throws -> CKRecord {
        let baseDate = Date(timeIntervalSince1970: 1_000)
        var session = ConnectionSession(id: sessionID, accountIdentifier: "account-v3", startedAt: baseDate)
        session.endedAt = baseDate.addingTimeInterval(30)
        session.endReason = .userDisconnected
        session.requiresExtendedPIDFormat = extended
        let meta = ConnectionSessionCloudMetadata(session: session, manifestDigest: digest)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .millisecondsSince1970

        let record = CKRecord(recordType: "ConnectionSessionMetadata")
        record["sessionID"] = sessionID.rawValue.uuidString.lowercased() as CKRecordValue
        record["manifestDigest"] = digest as CKRecordValue
        record["payloadFormatVersion"] = NSNumber(value: formatVersion)
        record["metadataData"] = try encoder.encode(meta) as CKRecordValue
        return record
    }

    private func makeManifestRecord(
        sessionID: ConnectionSessionID,
        digest: String,
        formatVersion: Int64
    ) -> CKRecord {
        let record = CKRecord(recordType: "ConnectionSessionRawLog")
        record["sessionID"] = sessionID.rawValue.uuidString.lowercased() as CKRecordValue
        record["manifestDigest"] = digest as CKRecordValue
        record["payloadFormatVersion"] = NSNumber(value: formatVersion)
        return record
    }
}
