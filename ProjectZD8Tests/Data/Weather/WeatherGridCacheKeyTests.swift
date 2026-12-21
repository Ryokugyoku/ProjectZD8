import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `WeatherGridCacheKey` の 5 km 空間格子量子化・高緯度クランプ・UTC 1 時間バケット境界を検証します。
final class WeatherGridCacheKeyTests: XCTestCase {
    /// 同一 5 km 格子かつ同一 UTC 1 時間バケット内の座標・時刻が同じキーになることを検証します。
    ///
    /// 責務: 格子内の微小な位置・時刻差で同一の空間×時間キャッシュキーが生成されることを確かめます。
    func testSameGridCellAndHourBucketProduceIdenticalKeys() throws {
        let coordA = try XCTUnwrap(GeoCoordinate(latitude: 35.015, longitude: 139.00))
        let coordB = try XCTUnwrap(GeoCoordinate(latitude: 35.040, longitude: 139.02))
        let dateA = Date(timeIntervalSince1970: 3_600 + 120)
        let dateB = Date(timeIntervalSince1970: 3_600 + 3_500)

        let keyA = WeatherGridCacheKey(coordinate: coordA, observedAt: dateA)
        let keyB = WeatherGridCacheKey(coordinate: coordB, observedAt: dateB)

        XCTAssertEqual(keyA, keyB)
        XCTAssertEqual(keyA.hashValue, keyB.hashValue)
        XCTAssertEqual(keyA.storageFileName, keyB.storageFileName)
        XCTAssertEqual(keyA.utcHourBucket, 1)
    }

    /// 隣接する 5 km 格子外や負座標境界では別のキーになることを検証します。
    ///
    /// 責務: 緯度方向・経度方向の格子ステップを超えた移動と負座標の床関数丸めが区別されることを確かめます。
    func testCoordinatesOutsideGridCellProduceDifferentKeys() throws {
        let baseCoord = try XCTUnwrap(GeoCoordinate(latitude: 35.015, longitude: 139.00))
        let northNeighbor = try XCTUnwrap(GeoCoordinate(latitude: 35.060, longitude: 139.00))
        let eastNeighbor = try XCTUnwrap(GeoCoordinate(latitude: 35.015, longitude: 139.06))
        let observedAt = Date(timeIntervalSince1970: 7_200)

        let baseKey = WeatherGridCacheKey(coordinate: baseCoord, observedAt: observedAt)
        let northKey = WeatherGridCacheKey(coordinate: northNeighbor, observedAt: observedAt)
        let eastKey = WeatherGridCacheKey(coordinate: eastNeighbor, observedAt: observedAt)

        XCTAssertNotEqual(baseKey.latitudeBucket, northKey.latitudeBucket)
        XCTAssertNotEqual(baseKey, northKey)
        XCTAssertNotEqual(baseKey.longitudeBucket, eastKey.longitudeBucket)
        XCTAssertNotEqual(baseKey, eastKey)

        let negativeCoord = try XCTUnwrap(GeoCoordinate(latitude: -0.01, longitude: -0.01))
        let negativeKey = WeatherGridCacheKey(coordinate: negativeCoord, observedAt: observedAt)
        XCTAssertEqual(negativeKey.latitudeBucket, -1)
        XCTAssertEqual(negativeKey.longitudeBucket, -1)
    }

    /// 高緯度（±85°〜±90°）で `cos` が 0.1 に下限クランプされ発散・クラッシュしないことを検証します。
    ///
    /// 責務: 極地付近でも経度ステップが有限かつ `0.45°` にクランプされ有効なキーが生成されることを確かめます。
    func testHighLatitudeClampsCosineAndAvoidsCrash() throws {
        let expectedClampedStep = WeatherGridCacheKey.latitudeGridStepDegrees / WeatherGridCacheKey.minimumCosineClamp
        let date = Date(timeIntervalSince1970: 10_800)

        for latitude in [85.0, 89.9, 90.0, -85.0, -90.0] {
            let coord = try XCTUnwrap(GeoCoordinate(latitude: latitude, longitude: 179.9))
            let key = WeatherGridCacheKey(coordinate: coord, observedAt: date)
            let step = WeatherGridCacheKey.longitudeGridStepDegrees(forLatitudeBucket: key.latitudeBucket)

            XCTAssertTrue(step.isFinite)
            XCTAssertEqual(step, expectedClampedStep, accuracy: 1e-9)
        }
    }

    /// UTC 1 時間バケットの境界（59 分 59 秒 vs 00 分 00 秒）と開始・終了時刻を検証します。
    ///
    /// 責務: 正時を跨ぐ 1 秒差で別バケットへ分類され、`utcHourEndDate - utcHourStartDate == 3600` 秒であることを確かめます。
    func testUTCHourBucketBoundaryAndStartEndDates() throws {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671))
        let beforeBoundary = Date(timeIntervalSince1970: 7_199)
        let atBoundary = Date(timeIntervalSince1970: 7_200)

        let beforeKey = WeatherGridCacheKey(coordinate: coordinate, observedAt: beforeBoundary)
        let boundaryKey = WeatherGridCacheKey(coordinate: coordinate, observedAt: atBoundary)

        XCTAssertEqual(beforeKey.utcHourBucket, 1)
        XCTAssertEqual(boundaryKey.utcHourBucket, 2)
        XCTAssertNotEqual(beforeKey, boundaryKey)

        XCTAssertEqual(beforeKey.utcHourStartDate, Date(timeIntervalSince1970: 3_600))
        XCTAssertEqual(beforeKey.utcHourEndDate, Date(timeIntervalSince1970: 7_200))
        XCTAssertEqual(boundaryKey.utcHourStartDate, Date(timeIntervalSince1970: 7_200))
        XCTAssertEqual(boundaryKey.utcHourEndDate.timeIntervalSince(boundaryKey.utcHourStartDate), 3_600.0, accuracy: 1e-9)
    }

    /// 明示イニシャライザ、`storageFileName`、および `Codable` ラウンドトリップを検証します。
    ///
    /// 責務: ファイル名形式と符号化・復号による同一性の保持を確かめます。
    func testStorageFileNameAndCodableRoundTrip() throws {
        let key = WeatherGridCacheKey(latitudeBucket: 778, longitudeBucket: 2_529, utcHourBucket: 472_222)
        XCTAssertEqual(key.storageFileName, "grid_778_2529_472222.json")

        let data = try JSONEncoder().encode(key)
        let decoded = try JSONDecoder().decode(WeatherGridCacheKey.self, from: data)
        XCTAssertEqual(decoded, key)
    }
}
