import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 整備記録の同期で、写真の画像をカタログから分けてアップロード・取得する分岐を仕様(§9.2)から検証します。
@MainActor
final class SynchronizeMaintenanceRecordsUseCasePhotoUploadTests: XCTestCase {
    private typealias Fixture = MaintenancePhotoSyncFixture

    /// 新しい写真が、確認のあとにアップロードされ、カタログには空で、端末内には画像つきで保存されることを検証します。
    ///
    /// 責務: 手順5と手順7の組み合わせを確認します。
    func testNewLocalPhotoIsUploadedAndCatalogKeepsNoImage() async throws {
        let photoID = UUID()
        let record = Fixture.record(photos: [Fixture.photo(photoID, bytes: "image")])
        let fixture = Fixture(local: [record])

        try await fixture.run()

        XCTAssertEqual(fixture.photos.existenceChecks, [[photoID]])
        XCTAssertEqual(fixture.photos.uploadedPhotos.map(\.id), [photoID])
        XCTAssertEqual(fixture.photos.uploadedPhotos.first?.data, Data("image".utf8))
        XCTAssertEqual(fixture.photos.fetchRequests, [])
        XCTAssertEqual(fixture.photos.deleteRequests, [])
        let catalogPhoto = try XCTUnwrap(fixture.storedCatalog(record.id)?.photos.first)
        XCTAssertEqual(catalogPhoto.id, photoID)
        XCTAssertEqual(catalogPhoto.caption, "cap-image")
        XCTAssertTrue(catalogPhoto.data.isEmpty)
        XCTAssertEqual(fixture.storedLocal(record.id)?.photos.first?.data, Data("image".utf8))
    }

    /// 端末に画像が無い写真が、まとめて取得され、端末内へ画像つきで保存されることを検証します。
    ///
    /// 責務: 手順4の取得と、アップロード済みの写真を再アップロードしないことを確認します。
    func testPhotoMissingLocallyIsFetchedAndSavedLocally() async throws {
        let photoID = UUID()
        let record = Fixture.record(photos: [Fixture.emptyPhoto(photoID)])
        let fixture = Fixture(catalog: [record], remotePhotos: [photoID: Data("remote".utf8)])

        try await fixture.run()

        XCTAssertEqual(fixture.photos.fetchRequests, [[photoID]])
        XCTAssertEqual(fixture.storedLocal(record.id)?.photos.first?.data, Data("remote".utf8))
        XCTAssertTrue(try XCTUnwrap(fixture.storedCatalog(record.id)?.photos.first).data.isEmpty)
        XCTAssertEqual(fixture.photos.uploadedPhotos, [])
        XCTAssertEqual(fixture.photos.deleteRequests, [])
    }

    /// 遠隔にも無い写真が、失敗にならず、画像が空のまま残ることを検証します。
    ///
    /// 責務: 手順4の「遠隔にも無い ID は空のまま残す」を確認します。
    func testPhotoMissingEverywhereStaysEmptyWithoutFailure() async throws {
        let photoID = UUID()
        let record = Fixture.record(photos: [Fixture.emptyPhoto(photoID)])
        let fixture = Fixture(catalog: [record])

        try await fixture.run()

        XCTAssertEqual(fixture.photos.fetchRequests, [[photoID]])
        XCTAssertEqual(fixture.photos.uploadedPhotos, [])
        let kept = try XCTUnwrap(fixture.storedLocal(record.id)?.photos.first)
        XCTAssertEqual(kept.id, photoID)
        XCTAssertFalse(kept.hasImageData)
    }

    /// 画像入りの旧形式のカタログが、取得を呼ばずに1回アップロードされ、カタログは空になることを検証します。
    ///
    /// 責務: 旧形式の移行(手順3と手順5)を確認します。
    func testLegacyCatalogWithImageIsUploadedOnceWithoutFetch() async throws {
        let photoID = UUID()
        let record = Fixture.record(photos: [Fixture.photo(photoID, bytes: "legacy")])
        let fixture = Fixture(catalog: [record])

        try await fixture.run()

        XCTAssertEqual(fixture.photos.fetchRequests, [])
        XCTAssertEqual(fixture.photos.existenceChecks, [[photoID]])
        XCTAssertEqual(fixture.photos.uploadedPhotos.map(\.id), [photoID])
        XCTAssertEqual(fixture.photos.uploadedPhotos.first?.data, Data("legacy".utf8))
        XCTAssertEqual(fixture.storedLocal(record.id)?.photos.first?.data, Data("legacy".utf8))
        XCTAssertTrue(try XCTUnwrap(fixture.storedCatalog(record.id)?.photos.first).data.isEmpty)
    }

    /// カタログに空で載っていてもクラウド上で実レコードが欠損していれば再アップロードされ、クラウドに存在すれば再アップロードしないことを検証します。
    ///
    /// 責務: Issue #44 の欠損写真自動復旧と、存在時の不要アップロード抑止を確認します。
    func testPhotoListedEmptyInCatalogIsReuploadedWhenMissingFromRemoteAndSkippedWhenPresent() async throws {
        let missingID = UUID()
        let existingID = UUID()
        let localRecord = Fixture.record(photos: [Fixture.photo(missingID, bytes: "missing"), Fixture.photo(existingID, bytes: "present")])
        var catalogRecord = localRecord
        catalogRecord.photos = [Fixture.emptyPhoto(missingID), Fixture.emptyPhoto(existingID)]
        let fixture = Fixture(
            local: [localRecord],
            catalog: [catalogRecord],
            remotePhotos: [existingID: Data("present".utf8)]
        )

        try await fixture.run()

        XCTAssertEqual(fixture.photos.existenceChecks, [Set([missingID, existingID])])
        XCTAssertEqual(fixture.photos.uploadedPhotos.map(\.id), [missingID])
        XCTAssertEqual(fixture.photos.uploadedPhotos.first?.data, Data("missing".utf8))
        XCTAssertEqual(fixture.photos.remotePhotos[missingID], Data("missing".utf8))
        XCTAssertEqual(fixture.photos.fetchRequests, [])
        XCTAssertEqual(fixture.storedLocal(localRecord.id)?.photos.map(\.data), [Data("missing".utf8), Data("present".utf8)])
    }

    /// 遠隔に既にあると返された ID はアップロードされないことを検証します。
    ///
    /// 責務: `existingPhotoIDs` の結果を使って、無いものだけを `uploadPhoto` することを確認します。
    func testPhotoIDsReportedAsExistingAreNotUploaded() async throws {
        let existingID = UUID()
        let newID = UUID()
        let record = Fixture.record(photos: [Fixture.photo(existingID, bytes: "a"), Fixture.photo(newID, bytes: "b")])
        let fixture = Fixture(local: [record], remotePhotos: [existingID: Data("a".utf8)])

        try await fixture.run()

        XCTAssertEqual(fixture.photos.existenceChecks, [[existingID, newID]])
        XCTAssertEqual(fixture.photos.uploadedPhotos.map(\.id), [newID])
    }

    /// 同じ ID の画像が端末内とカタログにある時、端末内の画像が使われることを検証します。
    ///
    /// 責務: 手順3の「同じ ID は端末内を優先する」を確認します。
    func testLocalImageWinsOverCatalogImageForSameID() async throws {
        let photoID = UUID()
        let id = MaintenanceRecordID()
        let localRecord = Fixture.record(id: id, photos: [Fixture.photo(photoID, bytes: "local")], updatedAt: 100)
        let catalogRecord = Fixture.record(id: id, photos: [Fixture.photo(photoID, bytes: "catalog")], updatedAt: 200)
        let fixture = Fixture(local: [localRecord], catalog: [catalogRecord])

        try await fixture.run()

        XCTAssertEqual(fixture.photos.uploadedPhotos.map(\.data), [Data("local".utf8)])
        XCTAssertEqual(fixture.storedLocal(id)?.photos.first?.data, Data("local".utf8))
    }
}
