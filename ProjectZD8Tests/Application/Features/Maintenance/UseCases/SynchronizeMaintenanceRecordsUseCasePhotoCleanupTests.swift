import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 整備記録の同期で、写真の削除・削除済みの記録・ポートの失敗・写真なしの分岐を仕様(§9.2)から検証します。
@MainActor
final class SynchronizeMaintenanceRecordsUseCasePhotoCleanupTests: XCTestCase {
    private typealias Fixture = MaintenancePhotoSyncFixture

    /// 記録から外した写真が、遠隔から削除されることを検証します。
    ///
    /// 責務: 手順6(統合前に在って生きていない ID の削除)を確認します。
    func testPhotoRemovedFromRecordIsDeletedRemotely() async throws {
        let removedID = UUID()
        let id = MaintenanceRecordID()
        let newer = Fixture.record(id: id, photos: [], updatedAt: 200)
        let older = Fixture.record(id: id, photos: [Fixture.emptyPhoto(removedID)], updatedAt: 100)
        let fixture = Fixture(local: [newer], catalog: [older], remotePhotos: [removedID: Data("x".utf8)])

        try await fixture.run()

        XCTAssertEqual(fixture.photos.deleteRequests, [[removedID]])
        XCTAssertNil(fixture.photos.remotePhotos[removedID])
        XCTAssertEqual(fixture.storedLocal(id)?.photos, [])
        XCTAssertEqual(fixture.photos.uploadedPhotos, [])
    }

    /// 残した写真は削除されないことを検証します。
    ///
    /// 責務: 生きている写真の ID が削除の対象に入らないことを確認します。
    func testPhotoStillInRecordIsNotDeleted() async throws {
        let keptID = UUID()
        let record = Fixture.record(photos: [Fixture.emptyPhoto(keptID)])
        let fixture = Fixture(catalog: [record], remotePhotos: [keptID: Data("x".utf8)])

        try await fixture.run()

        XCTAssertEqual(fixture.photos.deleteRequests, [])
        XCTAssertEqual(fixture.photos.remotePhotos[keptID], Data("x".utf8))
    }

    /// 削除済みの記録の写真が、両方の保存で空になり、遠隔から削除されることを検証します。
    ///
    /// 責務: 手順2と手順6を確認します。画像のアップロードや取得はしないことも確かめます。
    func testDeletedRecordPhotosAreEmptiedAndDeleted() async throws {
        let photoID = UUID()
        let record = Fixture.record(photos: [Fixture.photo(photoID, bytes: "image")], updatedAt: 300, deletedAt: 300)
        let fixture = Fixture(local: [record], remotePhotos: [photoID: Data("image".utf8)])

        try await fixture.run()

        XCTAssertEqual(fixture.storedLocal(record.id)?.photos, [])
        XCTAssertEqual(fixture.storedCatalog(record.id)?.photos, [])
        XCTAssertNotNil(fixture.storedLocal(record.id)?.deletedAt)
        XCTAssertEqual(fixture.photos.deleteRequests, [[photoID]])
        XCTAssertNil(fixture.photos.remotePhotos[photoID])
        XCTAssertEqual(fixture.photos.uploadedPhotos, [])
        XCTAssertEqual(fixture.photos.fetchRequests, [])
    }

    /// 存在確認が失敗した時、同期が投げ、どちらの保存もされないことを検証します。
    ///
    /// 責務: `existingPhotoIDs` の失敗の伝播を確認します。
    func testExistenceCheckFailureThrowsAndSavesNothing() async {
        let fixture = makeFailureFixture()
        fixture.photos.existenceError = .init(port: "existence")
        await assertThrowsAndSavesNothing(fixture, port: "existence")
    }

    /// アップロードが失敗した時、同期が投げ、どちらの保存もされないことを検証します。
    ///
    /// 責務: `uploadPhoto` の失敗の伝播を確認します。
    func testUploadFailureThrowsAndSavesNothing() async {
        let fixture = makeFailureFixture()
        fixture.photos.uploadError = .init(port: "upload")
        await assertThrowsAndSavesNothing(fixture, port: "upload")
    }

    /// 画像の取得が失敗した時、同期が投げ、どちらの保存もされないことを検証します。
    ///
    /// 責務: `photoData` の失敗の伝播を確認します。
    func testFetchFailureThrowsAndSavesNothing() async {
        let fixture = makeFailureFixture()
        fixture.photos.fetchError = .init(port: "fetch")
        await assertThrowsAndSavesNothing(fixture, port: "fetch")
    }

    /// 削除が失敗した時、遠隔カタログは確定済みだがローカル置換は実行されず失敗が伝播することを検証します。
    ///
    /// 責務: カタログ確定後の写真削除失敗時にエラーが伝播し、ローカルに旧参照が残る（次回同期で再試行可能）ことを確認します。
    func testDeleteFailureThrowsAfterCatalogSaveWithoutMutatingLocal() async {
        let fixture = makeFailureFixture()
        fixture.photos.deleteError = .init(port: "delete")
        do {
            try await fixture.fixture.run()
            XCTFail("delete が失敗したのに同期が成功しました。")
        } catch {
            XCTAssertEqual(error as? MaintenancePhotoRemoteStoreFake.InjectedFailure, .init(port: "delete"))
        }
        XCTAssertEqual(fixture.fixture.local.storedRecords, fixture.initialLocal)
        XCTAssertNotEqual(fixture.fixture.catalog.storedRecords, fixture.initialCatalog)
    }

    /// 写真が1枚も関わらない時、ポートを1回も呼ばず、記録は通常どおり保存されることを検証します。
    ///
    /// 責務: 写真なしの同期が追加の通信を起こさないことを確認します。
    func testNoPhotosCallsNoPortAndStillSavesRecords() async throws {
        let localRecord = Fixture.record()
        let catalogRecord = Fixture.record()
        let deletedRecord = Fixture.record(updatedAt: 300, deletedAt: 300)
        let fixture = Fixture(local: [localRecord, deletedRecord], catalog: [catalogRecord])

        let visible = try await fixture.run()

        XCTAssertEqual(fixture.photos.totalCallCount, 0)
        XCTAssertEqual(Set(visible.map(\.id)), [localRecord.id, catalogRecord.id])
        XCTAssertNotNil(fixture.storedLocal(localRecord.id))
        XCTAssertEqual(Set(fixture.catalog.storedRecords.map(\.id)), [localRecord.id, catalogRecord.id, deletedRecord.id])
    }

    /// 検証対象と、初期の端末内・カタログの記録の組です。
    private struct FailureFixture {
        /// 検証対象の組です。
        let fixture: Fixture
        /// 端末内の初期の記録です。
        let initialLocal: [MaintenanceRecord]
        /// カタログの初期の記録です。
        let initialCatalog: [MaintenanceRecord]

        /// 写真のポートのFakeです。
        var photos: MaintenancePhotoRemoteStoreFake { fixture.photos }
    }

    /// 4つのポートがすべて呼ばれる初期状態を作ります。
    ///
    /// 責務: 新しい写真(確認とアップロード)、端末に無い写真(取得)、外した写真(削除)を1回の同期に含めます。
    private func makeFailureFixture() -> FailureFixture {
        let newRecord = Fixture.record(photos: [Fixture.photo(UUID(), bytes: "new")])
        let missingRecord = Fixture.record(photos: [Fixture.emptyPhoto(UUID())])
        let id = MaintenanceRecordID()
        let removedLocal = Fixture.record(id: id, photos: [], updatedAt: 200)
        let removedCatalog = Fixture.record(id: id, photos: [Fixture.emptyPhoto(UUID())], updatedAt: 100)
        let initialLocal = [newRecord, removedLocal]
        let initialCatalog = [missingRecord, removedCatalog]
        return FailureFixture(
            fixture: Fixture(local: initialLocal, catalog: initialCatalog),
            initialLocal: initialLocal,
            initialCatalog: initialCatalog
        )
    }

    /// 同期が失敗し、端末内もカタログも初期のままであることを確認します。
    ///
    /// 責務: 失敗した時に `replaceAll` も `saveRecords` も呼ばれないことの検証を共通化します。
    private func assertThrowsAndSavesNothing(_ failure: FailureFixture, port: String) async {
        do {
            try await failure.fixture.run()
            XCTFail("\(port) が失敗したのに同期が成功しました。")
        } catch {
            XCTAssertEqual(error as? MaintenancePhotoRemoteStoreFake.InjectedFailure, .init(port: port))
        }
        XCTAssertEqual(failure.fixture.local.storedRecords, failure.initialLocal)
        XCTAssertEqual(failure.fixture.catalog.storedRecords, failure.initialCatalog)
    }
}
