import XCTest
@testable import ProjectZD8

/// `MaintenancePhoto` の符号化を仕様(§9.1)から検証します。
final class MaintenancePhotoCodableTests: XCTestCase {
    /// 検証用の写真 ID です。
    private let photoID = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!

    /// 画像が空の時、JSON に `data` キーが無いことを検証します。
    ///
    /// 責務: 空の画像を書き出さないことを確認します。
    func testEmptyDataIsOmittedFromJSON() throws {
        let photo = MaintenancePhoto(id: photoID, data: Data(), caption: "cap", capturedAt: Date(timeIntervalSince1970: 10))

        let object = try jsonObject(try JSONEncoder().encode(photo))

        XCTAssertNil(object["data"])
        XCTAssertEqual(object["caption"] as? String, "cap")
        XCTAssertEqual((object["id"] as? String)?.lowercased(), photoID.uuidString.lowercased())
        XCTAssertNotNil(object["capturedAt"])
    }

    /// 画像がある時、JSON に `data` キーがあることを検証します。
    ///
    /// 責務: 画像を従来どおり書き出すことを確認します。
    func testNonEmptyDataIsWrittenToJSON() throws {
        let photo = MaintenancePhoto(id: photoID, data: Data([1, 2, 3]), caption: "cap")

        let object = try jsonObject(try JSONEncoder().encode(photo))

        XCTAssertEqual(object["data"] as? String, Data([1, 2, 3]).base64EncodedString())
    }

    /// `data` キーの無い JSON が、空の `Data` で読めることを検証します。
    ///
    /// 責務: 画像なしの写真の読み込みを確認します。
    func testMissingDataKeyDecodesToEmptyData() throws {
        let json = """
        {"id":"\(photoID.uuidString)","caption":"cap","capturedAt":10}
        """

        let photo = try JSONDecoder().decode(MaintenancePhoto.self, from: Data(json.utf8))

        XCTAssertEqual(photo.id, photoID)
        XCTAssertEqual(photo.data, Data())
        XCTAssertEqual(photo.caption, "cap")
        XCTAssertEqual(photo.capturedAt, Date(timeIntervalSinceReferenceDate: 10))
    }

    /// `data` を含む既存の JSON が、そのまま読めることを検証します。
    ///
    /// 責務: 旧形式の読み込みを確認します。
    func testLegacyJSONWithDataDecodes() throws {
        let json = """
        {"id":"\(photoID.uuidString)","data":"AQID","caption":"old","capturedAt":20}
        """

        let photo = try JSONDecoder().decode(MaintenancePhoto.self, from: Data(json.utf8))

        XCTAssertEqual(photo.data, Data([1, 2, 3]))
        XCTAssertEqual(photo.caption, "old")
    }

    /// 画像あり・なしの両方で、往復して等しいことを検証します。
    ///
    /// 責務: 符号化と復号が値を変えないことを確認します。
    func testRoundTripPreservesValue() throws {
        let withData = MaintenancePhoto(id: photoID, data: Data([9, 8, 7]), caption: "a", capturedAt: Date(timeIntervalSince1970: 30))
        let withoutData = MaintenancePhoto(id: UUID(), data: Data(), caption: "b", capturedAt: Date(timeIntervalSince1970: 40))

        for photo in [withData, withoutData] {
            let decoded = try JSONDecoder().decode(MaintenancePhoto.self, from: try JSONEncoder().encode(photo))
            XCTAssertEqual(decoded, photo)
        }
    }

    /// `hasImageData` が画像の有無を表すことを検証します。
    ///
    /// 責務: 空は false、1バイトでもあれば true を確認します。
    func testHasImageDataReflectsData() {
        XCTAssertFalse(MaintenancePhoto(data: Data()).hasImageData)
        XCTAssertTrue(MaintenancePhoto(data: Data([0])).hasImageData)
    }

    /// JSON を辞書へ変換します。
    ///
    /// 責務: キーの有無を調べるために JSON オブジェクトを取り出します。
    private func jsonObject(_ data: Data) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
