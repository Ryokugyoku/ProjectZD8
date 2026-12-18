import XCTest
@testable import ProjectZD8

/// `DrivingEnvironmentSample` と `DrivingEnvironmentSamplePoint` の外気温優先順位および `Codable` 不変条件を検証します。
final class DrivingEnvironmentSampleTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// `DrivingEnvironmentSample` のテストデータを組み立てます。
    ///
    /// 責務: 外気温優先判定や符号化検証に使う有効なサンプルインスタンスを生成します。
    private func makeSample(
        temperatureCelsius: Double? = 18.5,
        withOptionalFields: Bool = true
    ) throws -> DrivingEnvironmentSample {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671))
        guard withOptionalFields else {
            return DrivingEnvironmentSample(
                sequence: 1,
                coordinate: coordinate,
                observedAt: baseDate,
                distanceFromStartMeters: 5_000.0,
                temperatureCelsius: temperatureCelsius
            )
        }
        let projection = DrivingEnvironmentWindProjection(
            headwindMetersPerSecond: 2.0,
            crosswindMetersPerSecond: -1.5,
            relativeAngleDegrees: 36.87
        )
        return DrivingEnvironmentSample(
            sequence: 1,
            coordinate: coordinate,
            observedAt: baseDate,
            distanceFromStartMeters: 5_000.0,
            headingDegrees: 45.0,
            temperatureCelsius: temperatureCelsius,
            humidityRatio: 0.62,
            pressureHectopascals: 1013.2,
            precipitationIntensityMillimetersPerHour: 0.5,
            windSpeedMetersPerSecond: 2.5,
            windDirectionDegrees: 8.13,
            conditionCode: "clear",
            symbolName: "sun.max",
            windProjection: projection
        )
    }

    /// 有限な OBD-II 外気温（PID 0x46）が WeatherKit 外気温より優先されることを検証します。
    ///
    /// 責務: OBD 外気温と WeatherKit 外気温が両方ある場合に `.obdAmbient` が選ばれることを確かめます。
    func testEffectiveTemperaturePrefersFiniteOBDAmbient() throws {
        let sample = try makeSample(temperatureCelsius: 22.0)

        let zeroResult = sample.effectiveTemperature(obdAmbientCelsius: 0.0)
        XCTAssertEqual(zeroResult.celsius, 0.0)
        XCTAssertEqual(zeroResult.source, .obdAmbient)

        let negativeResult = sample.effectiveTemperature(obdAmbientCelsius: -12.5)
        XCTAssertEqual(negativeResult.celsius, -12.5)
        XCTAssertEqual(negativeResult.source, .obdAmbient)
    }

    /// OBD 外気温が `nil` または非有限値の場合に WeatherKit 外気温へフォールバックすることを検証します。
    ///
    /// 責務: `nil`・`NaN`・`±infinity` の OBD 外気温を無視して `.weatherKit` が採用されることを確かめます。
    func testEffectiveTemperatureFallsBackToWeatherKitWhenOBDIsMissingOrNonFinite() throws {
        let sample = try makeSample(temperatureCelsius: 19.3)

        for invalidOBD in [nil, Double.nan, Double.infinity, -Double.infinity] {
            let result = sample.effectiveTemperature(obdAmbientCelsius: invalidOBD)
            XCTAssertEqual(result.celsius, 19.3)
            XCTAssertEqual(result.source, .weatherKit)
        }
    }

    /// OBD 外気温・WeatherKit 外気温がいずれも欠損または非有限の場合に `.unavailable` となることを検証します。
    ///
    /// 責務: 両ソース不在時に 0°C 等へ丸めず `(nil, .unavailable)` を返すことを確かめます。
    func testEffectiveTemperatureReturnsUnavailableWhenBothMissingOrNonFinite() throws {
        let nilSample = try makeSample(temperatureCelsius: nil)
        let nilResult = nilSample.effectiveTemperature(obdAmbientCelsius: nil)
        XCTAssertNil(nilResult.celsius)
        XCTAssertEqual(nilResult.source, .unavailable)

        let nanSample = try makeSample(temperatureCelsius: .nan)
        let nanResult = nanSample.effectiveTemperature(obdAmbientCelsius: .infinity)
        XCTAssertNil(nanResult.celsius)
        XCTAssertEqual(nanResult.source, .unavailable)
    }

    /// `DrivingEnvironmentSample` の全フィールド有無での `Codable` ラウンドトリップを検証します。
    ///
    /// 責務: 全属性および全オプショナル `nil` 状態が欠落なく符号化・復号されることを確かめます。
    func testSampleCodableRoundTripWithFullAndMinimalFields() throws {
        let fullSample = try makeSample(temperatureCelsius: 24.5, withOptionalFields: true)
        let fullData = try JSONEncoder().encode(fullSample)
        XCTAssertEqual(try JSONDecoder().decode(DrivingEnvironmentSample.self, from: fullData), fullSample)

        let minimalSample = try makeSample(temperatureCelsius: nil, withOptionalFields: false)
        let minimalData = try JSONEncoder().encode(minimalSample)
        XCTAssertEqual(try JSONDecoder().decode(DrivingEnvironmentSample.self, from: minimalData), minimalSample)
    }

    /// `DrivingEnvironmentSample` が不正座標 JSON のデコードを拒否することを検証します。
    ///
    /// 責務: 範囲外の緯度（91°）および経度（-181°）のデコードが `DecodingError.dataCorrupted` で失敗することを確かめます。
    func testSampleDecodesFailsForOutOfRangeCoordinate() throws {
        let sample = try makeSample()
        let encoded = try JSONEncoder().encode(sample)

        for (latitude, longitude) in [(91.0, 139.0), (35.0, -181.0)] {
            var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            json["coordinate"] = ["latitude": latitude, "longitude": longitude]
            let mutatedData = try JSONSerialization.data(withJSONObject: json)

            XCTAssertThrowsError(try JSONDecoder().decode(DrivingEnvironmentSample.self, from: mutatedData)) { error in
                guard case DecodingError.dataCorrupted = error else {
                    return XCTFail("期待した DecodingError.dataCorrupted ではない: \(error)")
                }
            }
        }
    }

    /// `DrivingEnvironmentSamplePoint` の `Codable` ラウンドトリップと不正座標デコード拒否を検証します。
    ///
    /// 責務: 有効な地点の往復一致および範囲外座標（-90.1° / 180.1°）のデコード拒否を確かめます。
    func testSamplePointCodableRoundTripAndInvalidCoordinateRejection() throws {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let withHeading = DrivingEnvironmentSamplePoint(
            sequence: 0,
            coordinate: coordinate,
            observedAt: baseDate,
            distanceFromStartMeters: 0.0,
            headingDegrees: 270.0
        )
        let withoutHeading = DrivingEnvironmentSamplePoint(
            sequence: 2,
            coordinate: coordinate,
            observedAt: baseDate.addingTimeInterval(600),
            distanceFromStartMeters: 10_000.0,
            headingDegrees: nil
        )

        for point in [withHeading, withoutHeading] {
            let data = try JSONEncoder().encode(point)
            XCTAssertEqual(try JSONDecoder().decode(DrivingEnvironmentSamplePoint.self, from: data), point)
        }

        let validData = try JSONEncoder().encode(withHeading)
        for (latitude, longitude) in [(-90.1, 139.0), (35.0, 180.1)] {
            var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: validData) as? [String: Any])
            json["coordinate"] = ["latitude": latitude, "longitude": longitude]
            let mutatedData = try JSONSerialization.data(withJSONObject: json)

            XCTAssertThrowsError(try JSONDecoder().decode(DrivingEnvironmentSamplePoint.self, from: mutatedData)) { error in
                guard case DecodingError.dataCorrupted = error else {
                    return XCTFail("期待した DecodingError.dataCorrupted ではない: \(error)")
                }
            }
        }
    }
}
