import CloudKit
import CryptoKit
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CloudKitMaintenancePhotoRemoteStore` のレコード名・フィールド・有無・取得・削除・全削除を仕様(§9.3)から検証します。
@MainActor
final class CloudKitMaintenancePhotoRemoteStoreTests: XCTestCase {
    /// テストで使うアカウント識別子です。
    private let account = "account"

    /// アカウントの指紋(識別子の UTF-8 の SHA-256 の小文字16進)の期待値です。
    private func fingerprint(_ identifier: String) -> String {
        SHA256.hash(data: Data(identifier.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 期待するレコード ID です。
    private func expectedID(_ photoID: UUID, account identifier: String? = nil) -> CKRecord.ID {
        CKRecord.ID(recordName: "maintenance-photo-\(fingerprint(identifier ?? account))-\(photoID.uuidString.lowercased())")
    }

    /// 検証対象とフェイクの組を作ります。
    private func makeStore() -> (store: CloudKitMaintenancePhotoRemoteStore, records: InMemoryCloudKitPrivateRecordStore) {
        let records = InMemoryCloudKitPrivateRecordStore()
        return (CloudKitMaintenancePhotoRemoteStore(recordStore: records), records)
    }

    /// 遠隔にあるレコードを準備します。
    private func seedPhoto(_ records: InMemoryCloudKitPrivateRecordStore, _ photoID: UUID, account identifier: String? = nil, bytes: Data? = nil) throws {
        let record = CKRecord(recordType: "MaintenancePhoto", recordID: expectedID(photoID, account: identifier))
        record["accountFingerprint"] = fingerprint(identifier ?? account) as CKRecordValue
        record["photoID"] = photoID.uuidString.lowercased() as CKRecordValue
        if let bytes {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("photo-test-\(UUID().uuidString)")
            try bytes.write(to: url)
            addTeardownBlock { try? FileManager.default.removeItem(at: url) }
            record["photoAsset"] = CKAsset(fileURL: url)
        }
        records.seed(record)
    }

    /// アップロードが、決められたレコード名・種別・フィールドで保存し、一時ファイルを消すことを検証します。
    ///
    /// 責務: レコード名の規則、フィールド、Asset の中身、一時ファイルの後始末を確認します。
    func testUploadWritesRecordWithNameFieldsAndAssetThenRemovesTemporaryFile() async throws {
        let (store, records) = makeStore()
        let photoID = UUID()

        try await store.uploadPhoto(MaintenancePhoto(id: photoID, data: Data("image".utf8)), for: account)

        let saved = try XCTUnwrap(records.storedRecords[expectedID(photoID)])
        XCTAssertEqual(saved.recordType, "MaintenancePhoto")
        XCTAssertEqual(saved["accountFingerprint"] as? String, fingerprint(account))
        XCTAssertEqual(saved["photoID"] as? String, photoID.uuidString.lowercased())
        XCTAssertTrue(saved["photoAsset"] is CKAsset)
        XCTAssertEqual(records.overwrittenAssetBytes, [Data("image".utf8)])
        let temporaryURL = try XCTUnwrap(records.overwrittenAssetURLs.first)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryURL.path))
    }

    /// 同じ ID のアップロードが、新しい画像で上書きされることを検証します。
    ///
    /// 責務: レコードが増えず、最後の画像が保存されることを確認します。
    func testUploadSamePhotoIDTwiceOverwrites() async throws {
        let (store, records) = makeStore()
        let photoID = UUID()

        try await store.uploadPhoto(MaintenancePhoto(id: photoID, data: Data("one".utf8)), for: account)
        try await store.uploadPhoto(MaintenancePhoto(id: photoID, data: Data("two".utf8)), for: account)

        XCTAssertEqual(records.storedRecords.count, 1)
        XCTAssertEqual(records.overwrittenAssetBytes, [Data("one".utf8), Data("two".utf8)])
    }

    /// 保存が失敗した時、アップロードが投げ、一時ファイルが残らないことを検証します。
    ///
    /// 責務: 失敗の伝播と後始末を確認します。
    func testUploadFailureThrowsAndRemovesTemporaryFile() async throws {
        let (store, records) = makeStore()
        records.overwriteError = .overwrite

        do {
            try await store.uploadPhoto(MaintenancePhoto(id: UUID(), data: Data("x".utf8)), for: account)
            XCTFail("保存が失敗したのにアップロードが成功しました。")
        } catch {
            XCTAssertEqual(error as? InMemoryCloudKitPrivateRecordStore.InjectedError, .overwrite)
        }
        let temporaryURL = try XCTUnwrap(records.overwrittenAssetURLs.first)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryURL.path))
    }

    /// 有無の確認が、遠隔にある ID だけを返し、`desiredKeys: []` で1件ずつ取ることを検証します。
    ///
    /// 責務: 遠隔に無い ID と別アカウントの写真が結果に入らないことを確認します。
    func testExistingPhotoIDsReturnsOnlyRemoteOnesFetchingEachWithEmptyDesiredKeys() async throws {
        let (store, records) = makeStore()
        let presentA = UUID()
        let presentB = UUID()
        let absent = UUID()
        let otherAccountOnly = UUID()
        try seedPhoto(records, presentA)
        try seedPhoto(records, presentB)
        try seedPhoto(records, otherAccountOnly, account: "other")

        let found = try await store.existingPhotoIDs(among: [presentA, presentB, absent, otherAccountOnly], for: account)

        XCTAssertEqual(found, [presentA, presentB])
        XCTAssertEqual(records.recordDesiredKeysHistory.count, 4)
        XCTAssertTrue(records.recordDesiredKeysHistory.allSatisfy { $0 == [] })
    }

    /// 画像の取得が、`photoAsset` のファイルの中身を返し、遠隔に無い ID を結果に含めないことを検証します。
    ///
    /// 責務: 無い ID が失敗にならず、辞書に現れないことを確認します。
    func testPhotoDataReturnsAssetBytesAndOmitsMissingIDs() async throws {
        let (store, records) = makeStore()
        let presentA = UUID()
        let presentB = UUID()
        let absent = UUID()
        try seedPhoto(records, presentA, bytes: Data("aaa".utf8))
        try seedPhoto(records, presentB, bytes: Data("bbb".utf8))

        let result = try await store.photoData(for: [presentA, presentB, absent], accountIdentifier: account)

        XCTAssertEqual(result, [presentA: Data("aaa".utf8), presentB: Data("bbb".utf8)])
        XCTAssertNil(result[absent])
    }

    /// 削除が、指定した写真のレコードだけを消し、無い ID でも失敗しないことを検証します。
    ///
    /// 責務: `deleteRecordIfPresent` の対象と、残るレコードを確認します。
    func testDeletePhotosRemovesOnlyGivenAndToleratesMissing() async throws {
        let (store, records) = makeStore()
        let doomedA = UUID()
        let doomedB = UUID()
        let kept = UUID()
        let absent = UUID()
        for id in [doomedA, doomedB, kept] { try seedPhoto(records, id) }

        try await store.deletePhotos([doomedA, doomedB, absent], for: account)

        XCTAssertEqual(Set(records.deleteRequests), [expectedID(doomedA), expectedID(doomedB), expectedID(absent)])
        XCTAssertEqual(Set(records.storedRecords.keys), [expectedID(kept)])
    }

    /// 全削除が、指紋のクエリで取った全件を消し、他アカウントの写真は残すことを検証します。
    ///
    /// 責務: クエリの種別・フィールド・値と、削除の対象を確認します。
    func testDeleteAllPhotosDeletesEveryRecordFromFingerprintQuery() async throws {
        let (store, records) = makeStore()
        let own = [UUID(), UUID(), UUID()]
        let other = UUID()
        for id in own { try seedPhoto(records, id) }
        try seedPhoto(records, other, account: "other")

        try await store.deleteAllPhotos(for: account)

        XCTAssertEqual(records.queries.count, 1)
        XCTAssertEqual(records.queries.first?.type, "MaintenancePhoto")
        XCTAssertEqual(records.queries.first?.field, "accountFingerprint")
        XCTAssertEqual(records.queries.first?.value, fingerprint(account))
        XCTAssertEqual(Set(records.deleteRequests), Set(own.map { expectedID($0) }))
        XCTAssertEqual(Set(records.storedRecords.keys), [expectedID(other, account: "other")])
    }
}
