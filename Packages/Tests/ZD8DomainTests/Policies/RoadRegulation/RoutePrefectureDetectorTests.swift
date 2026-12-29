import Foundation
import XCTest
@testable import ZD8Domain

/// `RoutePrefectureDetector` の通過都道府県判定・長距離補間・精度フィルタ・離島非誤検出を検証します。
final class RoutePrefectureDetectorTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_790_000_000)

    /// 座標列およびサンプル列が空の時は空集合を返すことを確かめます。
    ///
    /// 責務: 空入力に対して誤検出やクラッシュが起きないことを保証します。
    func testEmptyInputReturnsEmptySet() {
        let detector = RoutePrefectureDetector()

        XCTAssertTrue(detector.detect(coordinates: []).isEmpty)
        XCTAssertTrue(detector.detect(samples: []).isEmpty)
    }

    /// 日本国外の座標列では空集合を返すことを確かめます。
    ///
    /// 責務: 候補矩形に一切交差しない海外座標の枝刈りを確認します。
    func testOverseasCoordinatesReturnEmptySet() throws {
        let detector = RoutePrefectureDetector()
        let coordinates = [
            try coordinate(21.3069, -157.8583), // ホノルル
            try coordinate(37.5665, 126.9780),  // ソウル
            try coordinate(51.5074, -0.1278),   // ロンドン
        ]

        XCTAssertTrue(detector.detect(coordinates: coordinates).isEmpty)
    }

    /// 単県内の複数点走行でその都道府県のみが検出されることを確かめます。
    ///
    /// 責務: 単一点および同一県内の複数座標で正しい県コードだけを返すことを確認します。
    func testSinglePrefectureCoordinatesDetectOnlyThatPrefecture() throws {
        let detector = RoutePrefectureDetector()
        let tokyoStation = try coordinate(35.6812, 139.7671)
        let shinjuku = try coordinate(35.6896, 139.7006)

        XCTAssertEqual(detector.detect(coordinates: [tokyoStation]), [try prefecture(13)])
        XCTAssertEqual(detector.detect(coordinates: [tokyoStation, shinjuku]), [try prefecture(13)])
    }

    /// 県境を跨ぐ連続座標で通過した都道府県がすべて検出されることを確かめます。
    ///
    /// 責務: 東京から神奈川への県境跨ぎ走行で両県が検出されることを確認します。
    func testCrossBorderCoordinatesDetectAllTraversedPrefectures() throws {
        let detector = RoutePrefectureDetector()
        let coordinates = [
            try coordinate(35.6812, 139.7671), // 東京
            try coordinate(35.4437, 139.6380), // 神奈川（横浜）
        ]

        XCTAssertEqual(
            detector.detect(coordinates: coordinates),
            [try prefecture(13), try prefecture(14)]
        )
    }

    /// 長距離区間の線形補間によって、中間点にある通過県が取りこぼされず検出されることを確かめます。
    ///
    /// 責務: `maximumInterpolationSpacingMeters` を超える区間が補間され、しきい値が十分大きければ補間されないことを確認します。
    func testLongSpanInterpolationDetectsIntermediatePrefecture() throws {
        // 茨城（水戸）から埼玉（大宮）への直線上の中点付近は栃木県南東部または千葉県北西部を通過する設定として、
        // 名古屋(愛知: 35.18, 136.91) -> 大津(滋賀: 35.00, 135.87) では中間に岐阜/三重が位置する。
        // ここでは東京都心(35.68, 139.77) -> 栃木県宇都宮(36.56, 139.88) を結ぶと、中間点が埼玉県(36.12, 139.825)を通る。
        let start = try coordinate(35.6812, 139.7671) // 東京（13）
        let end = try coordinate(36.5551, 139.8828)   // 栃木（09）
        let interpolated = RoutePrefectureDetector(maximumInterpolationSpacingMeters: 2_000)
        let uninterpolated = RoutePrefectureDetector(maximumInterpolationSpacingMeters: 500_000)

        let withInterpolation = interpolated.detect(coordinates: [start, end])
        let withoutInterpolation = uninterpolated.detect(coordinates: [start, end])

        XCTAssertTrue(withInterpolation.contains(try prefecture(13)))
        XCTAssertTrue(withInterpolation.contains(try prefecture(9)))
        XCTAssertTrue(withInterpolation.contains(try prefecture(11)))
        XCTAssertEqual(withoutInterpolation, [try prefecture(13), try prefecture(9)])
    }

    /// 東京都・沖縄県・鹿児島県・長崎県の離島をそれぞれの県として検出し、本土や海域で誤検出しないことを確かめます。
    ///
    /// 責務: 離島分割矩形により、本州中部・九州北部・外洋で離島を持つ4都県が誤ヒットしないことを保証します。
    func testRemoteIslandsAreDetectedWithoutFalsePositivesOnMainlandOrOcean() throws {
        let detector = RoutePrefectureDetector()

        // 離島ごとの検出確認
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(27.0944, 142.1919)]), [try prefecture(13)]) // 小笠原・父島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(33.1120, 139.7890)]), [try prefecture(13)]) // 八丈島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(20.4250, 136.0810)]), [try prefecture(13)]) // 沖ノ鳥島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(24.2890, 153.9800)]), [try prefecture(13)]) // 南鳥島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(26.2124, 127.6809)]), [try prefecture(47)]) // 沖縄本島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(24.8055, 125.2811)]), [try prefecture(47)]) // 宮古島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(24.3407, 124.1556)]), [try prefecture(47)]) // 石垣島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(30.3480, 130.5170)]), [try prefecture(46)]) // 屋久島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(28.3770, 129.4930)]), [try prefecture(46)]) // 奄美大島
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(32.6960, 128.8400)]), [try prefecture(42)]) // 五島福江
        XCTAssertEqual(detector.detect(coordinates: [try coordinate(34.2020, 129.2880)]), [try prefecture(42)]) // 対馬

        // 本土・海域で東京(13)・沖縄(47)・鹿児島(46)・長崎(42)が誤検出されないこと
        let nagoya = try coordinate(35.1815, 136.9066)
        XCTAssertEqual(detector.detect(coordinates: [nagoya]), [try prefecture(23)])

        let fukuoka = try coordinate(33.5902, 130.4017)
        XCTAssertEqual(detector.detect(coordinates: [fukuoka]), [try prefecture(40)])

        let kumamoto = try coordinate(32.8031, 130.7079)
        XCTAssertEqual(detector.detect(coordinates: [kumamoto]), [try prefecture(43)])

        let pacificOcean = try coordinate(30.0, 137.0)
        XCTAssertTrue(detector.detect(coordinates: [pacificOcean]).isEmpty)

        let eastChinaSea = try coordinate(28.0, 126.5)
        XCTAssertTrue(detector.detect(coordinates: [eastChinaSea]).isEmpty)
    }

    /// 水平精度しきい値を超えるサンプルのみを除外し、有効なサンプルが残れば検出を継続することを確かめます。
    ///
    /// 責務: 境界値(50.0m 許容・50.1m 除外)と、単発の劣化サンプル混在時に全滅しないことを確認します。
    func testSampleAccuracyFilteringRespectsBoundaryAndMixedSamples() throws {
        let detector = RoutePrefectureDetector()
        let boundaryValid = try sample(sequence: 1, lat: 35.6812, lon: 139.7671, accuracy: 50.0)
        let degraded = try sample(sequence: 2, lat: 34.6937, lon: 135.5023, accuracy: 50.1) // 大阪だが精度超過
        let validOsaka = try sample(sequence: 3, lat: 34.6937, lon: 135.5023, accuracy: 12.0)

        XCTAssertTrue(detector.detect(samples: [degraded]).isEmpty)
        XCTAssertEqual(detector.detect(samples: [boundaryValid]), [try prefecture(13)])
        XCTAssertEqual(detector.detect(samples: [degraded, validOsaka]), [try prefecture(27)])
    }

    /// 不正な補間設定値を与えても安全にクランプされ、分割上限が守られることを確かめます。
    ///
    /// 責務: `NaN`・非正の間隔・0以下の最大分割数が渡された時の防御的動作を確認します。
    func testSanitizesInvalidInterpolationParametersAndRespectsSegmentCap() throws {
        let start = try coordinate(35.6812, 139.7671) // 東京（13）
        let end = try coordinate(36.5551, 139.8828)   // 栃木（09）

        let sanitizedDetector = RoutePrefectureDetector(
            maximumInterpolationSpacingMeters: .nan,
            maximumInterpolationSegmentsPerSpan: 0
        )
        let detectedWithNan = sanitizedDetector.detect(coordinates: [start, end])
        XCTAssertEqual(detectedWithNan, [try prefecture(13), try prefecture(9)])

        let cappedDetector = RoutePrefectureDetector(
            maximumInterpolationSpacingMeters: 1.0,
            maximumInterpolationSegmentsPerSpan: 2
        )
        let detectedWithCap = cappedDetector.detect(coordinates: [start, end])
        XCTAssertTrue(detectedWithCap.contains(try prefecture(11)))
    }

    /// 全47都道府県コードの代表座標が少なくとも自県として検出可能であることを確かめます。
    ///
    /// 責務: `allRegions` テーブルに全47都道府県のエントリが欠落なく定義されていることを保証します。
    func testAllPrefecturesHaveReachableRegions() throws {
        let detector = RoutePrefectureDetector()
        let capitals: [(Int, Double, Double)] = [
            (1, 43.0621, 141.3544), (2, 40.8222, 140.7474), (3, 39.7036, 141.1527), (4, 38.2682, 140.8694),
            (5, 39.7186, 140.1024), (6, 38.2404, 140.3636), (7, 37.7503, 140.4676), (8, 36.3418, 140.4468),
            (9, 36.5657, 139.8836), (10, 36.3912, 139.0609), (11, 35.8574, 139.6489), (12, 35.6051, 140.1233),
            (13, 35.6895, 139.6917), (14, 35.4475, 139.6423), (15, 37.9024, 139.0232), (16, 36.6953, 137.2113),
            (17, 36.5947, 136.6256), (18, 36.0652, 136.2216), (19, 35.6642, 138.5684), (20, 36.6513, 138.1810),
            (21, 35.3912, 136.7223), (22, 34.9769, 138.3831), (23, 35.1802, 136.9066), (24, 34.7303, 136.5086),
            (25, 35.0045, 135.8686), (26, 35.0214, 135.7556), (27, 34.6863, 135.5200), (28, 34.6913, 135.1830),
            (29, 34.6853, 135.8327), (30, 34.2260, 135.1675), (31, 35.5036, 134.2383),
            (32, 35.4723, 133.0505), (33, 34.6618, 133.9344), (34, 34.3966, 132.4596), (35, 34.1858, 131.4714),
            (36, 34.0658, 134.5593), (37, 34.3401, 134.0434), (38, 33.8416, 132.7657), (39, 33.5597, 133.5311),
            (40, 33.6064, 130.4183), (41, 33.2494, 130.2988), (42, 32.7448, 129.8738), (43, 32.7898, 130.7417),
            (44, 33.2382, 131.6126), (45, 31.9111, 131.4239), (46, 31.5602, 130.5581), (47, 26.2124, 127.6809),
        ]

        for (code, lat, lon) in capitals {
            let detected = detector.detect(coordinates: [try coordinate(lat, lon)])
            XCTAssertTrue(detected.contains(try prefecture(code)), "都道府県コード \(code) が代表座標で検出されませんでした")
        }
    }

    /// テスト用の `JapanesePrefectureCode` を生成します。
    ///
    /// 責務: 無効な県コード指定をテスト失敗として扱います。
    private func prefecture(_ rawValue: Int) throws -> JapanesePrefectureCode {
        try XCTUnwrap(JapanesePrefectureCode(rawValue))
    }

    /// テスト用の `GeoCoordinate` を生成します。
    ///
    /// 責務: 無効座標のテストミスを即時失敗させます。
    private func coordinate(_ latitude: Double, _ longitude: Double) throws -> GeoCoordinate {
        try XCTUnwrap(GeoCoordinate(latitude: latitude, longitude: longitude))
    }

    /// テスト用の `ConnectionSessionLocationSample` を生成します。
    ///
    /// 責務: 指定の緯度・経度・水平精度を持つ位置サンプルを組み立てます。
    private func sample(
        sequence: Int64,
        lat: Double,
        lon: Double,
        accuracy: Double
    ) throws -> ConnectionSessionLocationSample {
        let fix = try XCTUnwrap(
            LocationFix(
                latitude: lat,
                longitude: lon,
                altitudeMeters: nil,
                horizontalAccuracyMeters: accuracy,
                verticalAccuracyMeters: nil,
                speedMetersPerSecond: nil,
                courseDegrees: nil,
                observedAt: baseDate.addingTimeInterval(TimeInterval(sequence)),
                monotonicNanoseconds: UInt64(sequence) * 1_000_000_000
            )
        )
        return ConnectionSessionLocationSample(sequence: sequence, fix: fix)
    }
}
