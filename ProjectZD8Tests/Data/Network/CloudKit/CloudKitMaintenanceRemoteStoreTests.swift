import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CloudKitMaintenanceRemoteStore` の Asset 読書き、楽観ロック競合検知、一時ファイル削除、アカウント全削除を検証します。
@MainActor
final class CloudKitMaintenanceRemoteStoreTests: XCTestCase {
    private enum StubError: Error, Equatable {
        case deletionBlocked
        case fetchFailed
        case deletePhotosFailed
        case deleteRecordFailed
    }

    private final class GuardState {
        var shouldThrowServerChanged = false
        var shouldThrowNetworkError = false
        var shouldBlockDeletion = false
        var saveCallCount = 0
    }

    private final class TaggedCKRecord: CKRecord, @unchecked Sendable {
        private let stubChangeTag: String?

        init(recordType: String, recordID: CKRecord.ID, changeTag: String?) throws {
            let base = CKRecord(recordType: recordType, recordID: recordID)
            let archiver = NSKeyedArchiver(requiringSecureCoding: true)
            base.encode(with: archiver)
            archiver.finishEncoding()
            let unarchiver = try NSKeyedUnarchiver(forReadingFrom: archiver.encodedData)
            defer { unarchiver.finishDecoding() }
            self.stubChangeTag = changeTag
            super.init(coder: unarchiver)!
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var recordChangeTag: String? { stubChangeTag }
    }

    private var temporaryURLsToCleanup: [URL] = []

    override func tearDown() async throws {
        for url in temporaryURLsToCleanup {
            try? FileManager.default.removeItem(at: url)
        }
        temporaryURLsToCleanup.removeAll()
        try await super.tearDown()
    }

    /// レコード不在・Asset 不在・正常 Asset 復号・破損 JSON の各ケースを検証します。
    ///
    /// 責務: `fetchCatalog` が不在時は空・`nil` タグを返し、存在する Asset を復号することを確認します。
    func testFetchCatalogHandlesMissingRecordEmptyAssetDecodedRecordsAndCorruptedJSON() async throws {
        var nextRecord: CKRecord?
        let store = CloudKitMaintenanceRemoteStore(
            fetchRecord: { _ in nextRecord },
            saveRecord: { $0 },
            deleteRecord: { _ in }
        )

        let missing = try await store.fetchCatalog(for: "account")
        XCTAssertTrue(missing.records.isEmpty)
        XCTAssertNil(missing.changeTag)

        nextRecord = CKRecord(
            recordType: "MaintenanceCatalog",
            recordID: CloudKitMaintenanceRemoteStore.recordID(for: "account")
        )
        let withoutAsset = try await store.fetchCatalog(for: "account")
        XCTAssertTrue(withoutAsset.records.isEmpty)

        let record = MaintenanceRecord(
            vehicleID: VehicleID(),
            title: "Oil Change",
            photos: [MaintenancePhoto(id: UUID(), data: Data(), caption: "cap")],
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let assetURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-maint-catalog-\(UUID().uuidString).json")
        try JSONEncoder().encode([record]).write(to: assetURL)
        temporaryURLsToCleanup.append(assetURL)
        nextRecord?["catalogAsset"] = CKAsset(fileURL: assetURL)

        let decoded = try await store.fetchCatalog(for: "account")
        XCTAssertEqual(decoded.records, [record])

        let brokenURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-maint-broken-\(UUID().uuidString).json")
        try Data("not-json".utf8).write(to: brokenURL)
        temporaryURLsToCleanup.append(brokenURL)
        nextRecord?["catalogAsset"] = CKAsset(fileURL: brokenURL)
        do {
            _ = try await store.fetchCatalog(for: "account")
            XCTFail("破損 JSON の復号はエラーを送出する必要があります")
        } catch {
            XCTAssertTrue(error is DecodingError)
        }
    }

    /// 新規作成時の保存で JSON Asset が書き出され、一時ファイルが削除され、再作成時に競合検知されることを検証します。
    ///
    /// 責務: 保存ペイロード・一時ファイルの後始末・キャッシュ済みレコードに対する `nil` タグ保存の競合検出を確認します。
    func testSaveCatalogWritesAssetRemovesTemporaryFileAndDetectsCachedConflict() async throws {
        var savedBytes: Data?
        var capturedURL: URL?
        let store = CloudKitMaintenanceRemoteStore(
            fetchRecord: { _ in nil },
            saveRecord: { record in
                if let asset = record["catalogAsset"] as? CKAsset, let url = asset.fileURL {
                    capturedURL = url
                    savedBytes = try Data(contentsOf: url)
                }
                return record
            },
            deleteRecord: { _ in }
        )
        let record = MaintenanceRecord(
            vehicleID: VehicleID(),
            title: "Brake Pad",
            updatedAt: Date(timeIntervalSince1970: 200)
        )

        try await store.saveCatalog([record], expectedChangeTag: nil, for: "account")

        let data = try XCTUnwrap(savedBytes)
        let decoded = try JSONDecoder().decode([MaintenanceRecord].self, from: data)
        XCTAssertEqual(decoded, [record])
        let temporaryURL = try XCTUnwrap(capturedURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryURL.path))

        do {
            try await store.saveCatalog([record], expectedChangeTag: nil, for: "account")
            XCTFail("既存キャッシュありで changeTag nil の保存は競合になる必要があります")
        } catch {
            XCTAssertEqual(error as? MaintenanceRemoteStoreError, .conflict)
        }
    }

    /// 期待タグ不一致、未キャッシュでのタグ指定、および `CKError.serverRecordChanged` が `.conflict` へ変換されることを検証します。
    ///
    /// 責務: 楽観ロックの全競合検知経路、一般エラー伝播、アカウント削除確認ガードを確認します。
    func testSaveCatalogConflictDetectionErrorPropagationAndAccountDeletionGuard() async throws {
        let guardState = GuardState()
        let store = CloudKitMaintenanceRemoteStore(
            fetchRecord: { _ in
                CKRecord(
                    recordType: "MaintenanceCatalog",
                    recordID: CloudKitMaintenanceRemoteStore.recordID(for: "account")
                )
            },
            saveRecord: { record in
                guardState.saveCallCount += 1
                if guardState.shouldThrowServerChanged {
                    throw CKError(.serverRecordChanged)
                }
                if guardState.shouldThrowNetworkError {
                    throw CKError(.networkUnavailable)
                }
                return record
            },
            deleteRecord: { _ in },
            accountDeletionCheck: { _ in
                if guardState.shouldBlockDeletion { throw StubError.deletionBlocked }
            }
        )

        do {
            try await store.saveCatalog([], expectedChangeTag: "tag-1", for: "account")
            XCTFail("未取得状態でのタグ指定保存は競合になる必要があります")
        } catch {
            XCTAssertEqual(error as? MaintenanceRemoteStoreError, .conflict)
        }

        _ = try await store.fetchCatalog(for: "account")
        do {
            try await store.saveCatalog([], expectedChangeTag: "stale-tag", for: "account")
            XCTFail("タグ不一致は競合になる必要があります")
        } catch {
            XCTAssertEqual(error as? MaintenanceRemoteStoreError, .conflict)
        }

        try await store.deleteAllMaintenanceData(for: "account")
        guardState.shouldThrowServerChanged = true
        do {
            try await store.saveCatalog([], expectedChangeTag: nil, for: "account")
            XCTFail("serverRecordChanged は MaintenanceRemoteStoreError.conflict へ変換される必要があります")
        } catch {
            XCTAssertEqual(error as? MaintenanceRemoteStoreError, .conflict)
        }

        guardState.shouldThrowServerChanged = false
        guardState.shouldThrowNetworkError = true
        do {
            try await store.saveCatalog([], expectedChangeTag: nil, for: "account")
            XCTFail("serverRecordChanged 以外の CKError はそのまま伝播する必要があります")
        } catch let error as CKError {
            XCTAssertEqual(error.code, .networkUnavailable)
        }

        guardState.shouldThrowNetworkError = false
        guardState.shouldBlockDeletion = true
        let callsBeforeBlock = guardState.saveCallCount
        do {
            try await store.saveCatalog([], expectedChangeTag: nil, for: "account")
            XCTFail("アカウント削除チェック失敗が伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .deletionBlocked)
        }
        XCTAssertEqual(guardState.saveCallCount, callsBeforeBlock)
    }

    /// `fetchCatalog` で取得成功した後にサーバー側レコード消失（`nil` 返却）を再取得するとキャッシュもクリアされることを検証します。
    ///
    /// 責務: `fetchCatalog` が `nil` 取得時に `cachedRecords` をクリアし、`expectedChangeTag: nil` での新規保存を可能にすることを確認します。
    func testFetchCatalogClearsCacheWhenRecordDisappears() async throws {
        let account = "account-clear"
        let recordID = CloudKitMaintenanceRemoteStore.recordID(for: account)
        var remoteRecord: CKRecord? = CKRecord(recordType: "MaintenanceCatalog", recordID: recordID)
        let store = CloudKitMaintenanceRemoteStore(
            fetchRecord: { _ in remoteRecord },
            saveRecord: { $0 },
            deleteRecord: { _ in }
        )

        _ = try await store.fetchCatalog(for: account)
        do {
            try await store.saveCatalog([], expectedChangeTag: nil, for: account)
            XCTFail("キャッシュ存在時の nil タグ保存は競合になる必要があります")
        } catch {
            XCTAssertEqual(error as? MaintenanceRemoteStoreError, .conflict)
        }

        remoteRecord = nil
        _ = try await store.fetchCatalog(for: account)
        try await store.saveCatalog([], expectedChangeTag: nil, for: account)
    }

    /// `deleteAllMaintenanceData` がキャッシュ破棄・写真全削除・レコード削除を順に実行し、失敗を伝播することを検証します。
    ///
    /// 責務: 削除順序・レコード ID・平文アカウント非含有・失敗伝播を確認します。
    func testDeleteAllMaintenanceDataOrderCacheClearAndErrors() async throws {
        var events: [String] = []
        var deletePhotosError: Error?
        var deleteRecordError: Error?
        let store = CloudKitMaintenanceRemoteStore(
            fetchRecord: { _ in throw StubError.fetchFailed },
            saveRecord: { $0 },
            deleteRecord: { recordID in
                if let deleteRecordError { throw deleteRecordError }
                events.append("record:\(recordID.recordName)")
            },
            deleteAllPhotos: { account in
                if let deletePhotosError { throw deletePhotosError }
                events.append("photos:\(account)")
            }
        )

        let idA = CloudKitMaintenanceRemoteStore.recordID(for: "account-alpha")
        let idB = CloudKitMaintenanceRemoteStore.recordID(for: "account-beta")
        XCTAssertEqual(idA, CloudKitMaintenanceRemoteStore.recordID(for: "account-alpha"))
        XCTAssertNotEqual(idA, idB)
        XCTAssertFalse(idA.recordName.contains("account-alpha"))

        try await store.saveCatalog([], expectedChangeTag: nil, for: "account-alpha")
        try await store.deleteAllMaintenanceData(for: "account-alpha")
        XCTAssertEqual(events, ["photos:account-alpha", "record:\(idA.recordName)"])

        // キャッシュが消去されているため再度 expectedChangeTag: nil で新規保存できる
        try await store.saveCatalog([], expectedChangeTag: nil, for: "account-alpha")

        deletePhotosError = StubError.deletePhotosFailed
        do {
            try await store.deleteAllMaintenanceData(for: "account-alpha")
            XCTFail("写真全削除エラーが伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .deletePhotosFailed)
        }

        deletePhotosError = nil
        deleteRecordError = StubError.deleteRecordFailed
        do {
            try await store.deleteAllMaintenanceData(for: "account-alpha")
            XCTFail("レコード削除エラーが伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .deleteRecordFailed)
        }
    }

    /// 既存レコード取得後に一致する非 `nil` `expectedChangeTag` で更新成功し、返却タグへキャッシュ更新されることを検証します。
    ///
    /// 責務: `recordForSave` がキャッシュ済み `CKRecord` を再利用し、新タグへ更新後は旧タグ再送を競合検知することを確認します。
    func testSaveCatalogUpdatesExistingCachedRecordWhenExpectedChangeTagMatches() async throws {
        let account = "account-tag-update"
        let recordID = CloudKitMaintenanceRemoteStore.recordID(for: account)
        let initialRecord = try TaggedCKRecord(recordType: "MaintenanceCatalog", recordID: recordID, changeTag: "tag-1")
        let secondRecord = try TaggedCKRecord(recordType: "MaintenanceCatalog", recordID: recordID, changeTag: "tag-2")
        let thirdRecord = try TaggedCKRecord(recordType: "MaintenanceCatalog", recordID: recordID, changeTag: "tag-3")
        var passedRecords: [CKRecord] = []
        var decodedPayloads: [[MaintenanceRecord]] = []
        var responses = [secondRecord, thirdRecord]

        let store = CloudKitMaintenanceRemoteStore(
            fetchRecord: { _ in initialRecord },
            saveRecord: { record in
                passedRecords.append(record)
                if let asset = record["catalogAsset"] as? CKAsset, let url = asset.fileURL {
                    let payload = try JSONDecoder().decode([MaintenanceRecord].self, from: Data(contentsOf: url))
                    decodedPayloads.append(payload)
                }
                return responses.removeFirst()
            },
            deleteRecord: { _ in }
        )

        let fetched = try await store.fetchCatalog(for: account)
        XCTAssertEqual(fetched.changeTag, "tag-1")

        let firstPayload = MaintenanceRecord(
            vehicleID: VehicleID(),
            title: "First Update",
            updatedAt: Date(timeIntervalSince1970: 300)
        )
        try await store.saveCatalog([firstPayload], expectedChangeTag: "tag-1", for: account)
        XCTAssertEqual(passedRecords.count, 1)
        XCTAssertTrue(passedRecords[0] === initialRecord)
        XCTAssertEqual(decodedPayloads.first, [firstPayload])

        do {
            try await store.saveCatalog([], expectedChangeTag: "tag-1", for: account)
            XCTFail("キャッシュタグ更新後の旧タグ指定保存は競合になる必要があります")
        } catch {
            XCTAssertEqual(error as? MaintenanceRemoteStoreError, .conflict)
        }
        XCTAssertEqual(passedRecords.count, 1)

        let secondPayload = MaintenanceRecord(
            vehicleID: VehicleID(),
            title: "Second Update",
            updatedAt: Date(timeIntervalSince1970: 400)
        )
        try await store.saveCatalog([secondPayload], expectedChangeTag: "tag-2", for: account)
        XCTAssertEqual(passedRecords.count, 2)
        XCTAssertTrue(passedRecords[1] === secondRecord)
        XCTAssertEqual(decodedPayloads.last, [secondPayload])
    }
}
