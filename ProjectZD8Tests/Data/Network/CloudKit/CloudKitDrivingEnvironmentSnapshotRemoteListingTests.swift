import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CloudKitDrivingEnvironmentSnapshotRepository.remoteSessionIDs` の軽量列挙と検証規則をテストします。
@MainActor
final class CloudKitDrivingEnvironmentSnapshotRemoteListingTests: XCTestCase {
    private static let account = "account-alpha"
    private static let fingerprint = CloudKitRecordDigest.accountFingerprint(for: account)

    /// `payloadAsset` を取得しない `desiredKeys` で互換版セッション ID のみを列挙し、将来版はスキップします。
    ///
    /// 責務: `desiredKeys` 指定、現在版 UUID 抽出、将来版（v2）スキップを確認します。
    func testRemoteSessionIDsUsesDesiredKeysAndSkipsFutureFormatVersion() async throws {
        let store = InMemoryCloudKitPrivateRecordStore()
        let repository = CloudKitDrivingEnvironmentSnapshotRepository(store: store)
        let v1ID = ConnectionSessionID()
        let v2ID = ConnectionSessionID()
        let otherAccountID = ConnectionSessionID()

        store.seed(makeListingRecord(sessionID: v1ID.rawValue.uuidString.lowercased(), version: 1))
        store.seed(makeListingRecord(sessionID: v2ID.rawValue.uuidString.lowercased(), version: 2))
        store.seed(
            makeListingRecord(
                sessionID: otherAccountID.rawValue.uuidString.lowercased(),
                fingerprint: CloudKitRecordDigest.accountFingerprint(for: "account-beta"),
                version: 1
            )
        )

        let result = try await repository.remoteSessionIDs(for: Self.account)

        XCTAssertEqual(result, [v1ID])
        let desiredKeys = try XCTUnwrap(store.queryDesiredKeysHistory.last ?? nil)
        XCTAssertFalse(desiredKeys.contains(DrivingEnvironmentSnapshotPayload.payloadAssetKey))
        XCTAssertEqual(
            Set(desiredKeys),
            [
                DrivingEnvironmentSnapshotPayload.accountFingerprintKey,
                DrivingEnvironmentSnapshotPayload.sessionIDKey,
                DrivingEnvironmentSnapshotPayload.payloadFormatVersionKey
            ]
        )
    }

    /// `isOwnedRecord` 違反（別アカウント混入・レコード種別不一致）は形式版より先に `.integrityConflict` で拒否します。
    ///
    /// 責務: 所有権検証が最優先で評価され、形式版欠落があっても混入を拒否することを確認します。
    func testRemoteSessionIDsRejectsUnownedRecordBeforeFormatVersion() async {
        let store = ForeignRecordInjectingStore()
        let foreign = CKRecord(
            recordType: DrivingEnvironmentSnapshotPayload.recordType,
            recordID: CKRecord.ID(recordName: "foreign-env")
        )
        foreign[DrivingEnvironmentSnapshotPayload.accountFingerprintKey] =
            CloudKitRecordDigest.accountFingerprint(for: "account-beta")
        foreign[DrivingEnvironmentSnapshotPayload.sessionIDKey] = ConnectionSessionID().rawValue.uuidString.lowercased()
        store.recordsToReturn = [foreign]

        let repository = CloudKitDrivingEnvironmentSnapshotRepository(store: store)
        await assertIntegrityConflict {
            _ = try await repository.remoteSessionIDs(for: Self.account)
        }
    }

    /// `payloadFormatVersion` 欠落・型不正および不正 `sessionID` は `.integrityConflict` で拒否します。
    ///
    /// 責務: バージョン欠落レコードや破損 UUID がサイレントスキップされないことを確認します。
    func testRemoteSessionIDsRejectsMissingFormatVersionAndInvalidSessionUUID() async {
        let missingVersionStore = InMemoryCloudKitPrivateRecordStore()
        missingVersionStore.seed(
            makeListingRecord(sessionID: ConnectionSessionID().rawValue.uuidString.lowercased(), version: nil)
        )
        let missingVersionRepo = CloudKitDrivingEnvironmentSnapshotRepository(store: missingVersionStore)
        await assertIntegrityConflict {
            _ = try await missingVersionRepo.remoteSessionIDs(for: Self.account)
        }

        let invalidUUIDStore = InMemoryCloudKitPrivateRecordStore()
        invalidUUIDStore.seed(makeListingRecord(sessionID: "not-a-uuid", version: 1))
        let invalidUUIDRepo = CloudKitDrivingEnvironmentSnapshotRepository(store: invalidUUIDStore)
        await assertIntegrityConflict {
            _ = try await invalidUUIDRepo.remoteSessionIDs(for: Self.account)
        }
    }

    /// ストア検索エラーは包まずにそのまま伝播します。
    ///
    /// 責務: CloudKit 検索失敗が `.integrityConflict` や空集合へ潰されないことを確認します。
    func testRemoteSessionIDsPropagatesStoreQueryError() async {
        let store = InMemoryCloudKitPrivateRecordStore()
        store.queryError = .query
        let repository = CloudKitDrivingEnvironmentSnapshotRepository(store: store)

        do {
            _ = try await repository.remoteSessionIDs(for: Self.account)
            XCTFail("ストアエラーが送出されるべきです")
        } catch let error as InMemoryCloudKitPrivateRecordStore.InjectedError {
            XCTAssertEqual(error, .query)
        } catch {
            XCTFail("想定外のエラーです: \(error)")
        }
    }

    private func makeListingRecord(
        sessionID: String,
        fingerprint: String = fingerprint,
        version: Int64?
    ) -> CKRecord {
        let record = CKRecord(
            recordType: DrivingEnvironmentSnapshotPayload.recordType,
            recordID: CKRecord.ID(recordName: "env-\(UUID().uuidString)")
        )
        record[DrivingEnvironmentSnapshotPayload.accountFingerprintKey] = fingerprint
        record[DrivingEnvironmentSnapshotPayload.sessionIDKey] = sessionID
        if let version {
            record[DrivingEnvironmentSnapshotPayload.payloadFormatVersionKey] = NSNumber(value: version)
        }
        return record
    }

    private func assertIntegrityConflict(
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: () async throws -> Void
    ) async {
        do {
            try await body()
            XCTFail("integrityConflict が送出されませんでした", file: file, line: line)
        } catch let error as DrivingEnvironmentError {
            XCTAssertEqual(error, .integrityConflict, file: file, line: line)
        } catch {
            XCTFail("想定外のエラーです: \(error)", file: file, line: line)
        }
    }
}

@MainActor
private final class ForeignRecordInjectingStore: CloudKitPrivateRecordStore {
    var recordsToReturn: [CKRecord] = []

    func record(for id: CKRecord.ID, desiredKeys: [CKRecord.FieldKey]?) async throws -> CKRecord? { nil }
    func overwrite(_ record: CKRecord) async throws {}
    func deleteRecordIfPresent(_ id: CKRecord.ID) async throws {}

    func records(
        ofType recordType: String,
        whereField field: CKRecord.FieldKey,
        equals value: String,
        desiredKeys: [CKRecord.FieldKey]?
    ) async throws -> [CKRecord] {
        recordsToReturn
    }
}
