import CloudKit
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `CloudKitVehicleRemoteStore` の Asset 読書き、楽観ロック競合検知、一時ファイル削除、アカウント全削除を検証します。
@MainActor
final class CloudKitVehicleRemoteStoreTests: XCTestCase {
    private enum StubError: Error, Equatable {
        case deletionBlocked
        case fetchFailed
        case deleteFailed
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
    func testFetchCatalogHandlesMissingRecordEmptyAssetAndDecodedVehicles() async throws {
        var nextRecord: CKRecord?
        let store = CloudKitVehicleRemoteStore(
            fetchRecord: { _ in nextRecord },
            saveRecord: { $0 },
            deleteRecord: { _ in }
        )

        let missing = try await store.fetchCatalog(for: "account")
        XCTAssertTrue(missing.vehicles.isEmpty)
        XCTAssertNil(missing.changeTag)

        nextRecord = CKRecord(recordType: "VehicleCatalog", recordID: CloudKitVehicleRemoteStore.recordID(for: "account"))
        let withoutAsset = try await store.fetchCatalog(for: "account")
        XCTAssertTrue(withoutAsset.vehicles.isEmpty)

        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ", updatedAt: Date(timeIntervalSince1970: 100))
        let assetURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-catalog-\(UUID().uuidString).json")
        try JSONEncoder().encode([vehicle]).write(to: assetURL)
        temporaryURLsToCleanup.append(assetURL)
        nextRecord?["catalogAsset"] = CKAsset(fileURL: assetURL)

        let decoded = try await store.fetchCatalog(for: "account")
        XCTAssertEqual(decoded.vehicles, [vehicle])

        let brokenURL = FileManager.default.temporaryDirectory.appendingPathComponent("test-broken-\(UUID().uuidString).json")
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

    /// 新規作成時の保存で更新日時降順 JSON が保存され、一時ファイルが削除されることを検証します。
    ///
    /// 責務: 保存ペイロードの内容、一時ファイルの後始末、再作成時の楽観ロック競合を確認します。
    func testSaveCatalogWritesSortedAssetRemovesTemporaryFileAndDetectsUnexpectedCacheConflict() async throws {
        var savedBytes: Data?
        var capturedURL: URL?
        let store = CloudKitVehicleRemoteStore(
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
        let older = VehicleProfile(vin: "V1", name: "Old", updatedAt: Date(timeIntervalSince1970: 10))
        let newer = VehicleProfile(vin: "V2", name: "New", updatedAt: Date(timeIntervalSince1970: 20))

        try await store.saveCatalog([older, newer], expectedChangeTag: nil, for: "account")

        let data = try XCTUnwrap(savedBytes)
        let decoded = try JSONDecoder().decode([VehicleProfile].self, from: data)
        XCTAssertEqual(decoded.map(\.id), [newer.id, older.id])
        let temporaryURL = try XCTUnwrap(capturedURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temporaryURL.path))

        // 既にキャッシュ済みレコードがある状態で expectedChangeTag == nil の新規保存を試みると競合になる
        do {
            try await store.saveCatalog([newer], expectedChangeTag: nil, for: "account")
            XCTFail("既存キャッシュありで changeTag nil の保存は競合になる必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRemoteStoreError, .conflict)
        }
    }

    private final class GuardState {
        var shouldThrowServerChanged = false
        var shouldBlockDeletion = false
    }

    /// 期待タグ不一致、未キャッシュでのタグ指定、および `CKError.serverRecordChanged` が `.conflict` へ変換されることを検証します。
    ///
    /// 責務: 楽観ロックの競合検知経路を網羅確認します。
    func testSaveCatalogConflictDetectionAndAccountDeletionGuard() async throws {
        let guardState = GuardState()
        let store = CloudKitVehicleRemoteStore(
            fetchRecord: { _ in
                CKRecord(recordType: "VehicleCatalog", recordID: CloudKitVehicleRemoteStore.recordID(for: "account"))
            },
            saveRecord: { record in
                if guardState.shouldThrowServerChanged {
                    throw CKError(.serverRecordChanged)
                }
                return record
            },
            deleteRecord: { _ in },
            accountDeletionCheck: { _ in
                if guardState.shouldBlockDeletion { throw StubError.deletionBlocked }
            }
        )

        // キャッシュ未保持でタグ指定すると即競合
        do {
            try await store.saveCatalog([], expectedChangeTag: "tag-1", for: "account")
            XCTFail("未取得状態でのタグ指定保存は競合になる必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRemoteStoreError, .conflict)
        }

        // フェッチ後のキャッシュと別タグを指定しても競合（新規 CKRecord は recordChangeTag == nil）
        _ = try await store.fetchCatalog(for: "account")
        do {
            try await store.saveCatalog([], expectedChangeTag: "stale-tag", for: "account")
            XCTFail("タグ不一致は競合になる必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRemoteStoreError, .conflict)
        }

        // deleteAllVehicleData でキャッシュ消去後、serverRecordChanged を受けたら .conflict 変換
        try await store.deleteAllVehicleData(for: "account")
        guardState.shouldThrowServerChanged = true
        do {
            try await store.saveCatalog([], expectedChangeTag: nil, for: "account")
            XCTFail("serverRecordChanged は VehicleRemoteStoreError.conflict へ変換される必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRemoteStoreError, .conflict)
        }

        // アカウント削除済みの印がある場合は保存を実行しない
        guardState.shouldBlockDeletion = true
        do {
            try await store.saveCatalog([], expectedChangeTag: nil, for: "account")
            XCTFail("アカウント削除チェック失敗が伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .deletionBlocked)
        }
    }

    /// `deleteAllVehicleData` が期待レコード ID で削除を呼び出し、失敗を伝播することを検証します。
    ///
    /// 責務: 削除対象のレコード ID とキャッシュクリア、エラー伝播を確認します。
    func testDeleteAllVehicleDataDeletesExpectedRecordAndPropagatesErrors() async throws {
        var deletedIDs: [CKRecord.ID] = []
        var deleteError: Error?
        let store = CloudKitVehicleRemoteStore(
            fetchRecord: { _ in throw StubError.fetchFailed },
            saveRecord: { $0 },
            deleteRecord: { recordID in
                if let deleteError { throw deleteError }
                deletedIDs.append(recordID)
            }
        )

        try await store.deleteAllVehicleData(for: "account-1")
        XCTAssertEqual(deletedIDs, [CloudKitVehicleRemoteStore.recordID(for: "account-1")])

        deleteError = StubError.deleteFailed
        do {
            try await store.deleteAllVehicleData(for: "account-1")
            XCTFail("削除エラーが伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .deleteFailed)
        }
    }
}
