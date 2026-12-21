import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 走行環境サマリー（OBD 0x46 外気温優先合成・気象集計・利用不可理由維持）の構築規則を検証します。
@MainActor
final class RouteAnalysisEnvironmentSummaryTests: XCTestCase {
    private typealias Values = RouteAnalysisModelTestValues

    /// 検証用のスナップショットを生成します。
    ///
    /// 責務: 任意のサンプル群を含む有効な `DrivingEnvironmentSnapshot` を返します。
    private func makeSnapshot(samples: [DrivingEnvironmentSample]) throws -> DrivingEnvironmentSnapshot {
        try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: ConnectionSessionID(),
                accountIdentifier: Values.account,
                fetchedAt: DrivingRouteTestValues.date(10),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 5_000,
                samples: samples
            )
        )
    }

    /// 検証用の環境サンプルを生成します。
    ///
    /// 責務: 指定した気温・湿度・降水・風・天気コードを持つサンプルを返します。
    private func makeSample(
        sequence: Int,
        temperature: Double? = nil,
        humidityRatio: Double? = nil,
        precipitation: Double? = nil,
        windSpeed: Double? = nil,
        headwind: Double? = nil,
        crosswind: Double? = nil,
        conditionCode: String? = nil,
        symbolName: String? = nil
    ) throws -> DrivingEnvironmentSample {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76))
        let projection = headwind.map {
            DrivingEnvironmentWindProjection(
                headwindMetersPerSecond: $0,
                crosswindMetersPerSecond: crosswind ?? 0,
                relativeAngleDegrees: 0
            )
        }
        return DrivingEnvironmentSample(
            sequence: sequence,
            coordinate: coordinate,
            observedAt: DrivingRouteTestValues.date(TimeInterval(sequence)),
            distanceFromStartMeters: Double(sequence) * 1_000,
            headingDegrees: 0,
            temperatureCelsius: temperature,
            humidityRatio: humidityRatio,
            pressureHectopascals: 1013,
            precipitationIntensityMillimetersPerHour: precipitation,
            windSpeedMetersPerSecond: windSpeed,
            windDirectionDegrees: windSpeed != nil ? 180 : nil,
            conditionCode: conditionCode,
            symbolName: symbolName,
            windProjection: projection
        )
    }

    /// 責務: OBD PID 0x46 がある場合は WeatherKit 気温より優先し、湿度・降水・風・代表天気・出典URLを集計することを確かめます。
    func testAvailableSummaryPrefersOBDAmbientTemperatureAndAggregatesMetrics() throws {
        let samples = try [
            makeSample(
                sequence: 0,
                temperature: 15.0,
                humidityRatio: 0.60,
                precipitation: 0.0,
                windSpeed: 4.0,
                headwind: 2.0,
                crosswind: -1.5,
                conditionCode: "clear",
                symbolName: "sun.max"
            ),
            makeSample(
                sequence: 1,
                temperature: 17.0,
                humidityRatio: 0.80,
                precipitation: 2.4,
                windSpeed: 7.0,
                headwind: 4.0,
                crosswind: 3.5,
                conditionCode: "rain",
                symbolName: "cloud.rain"
            ),
            makeSample(
                sequence: 2,
                temperature: 16.0,
                humidityRatio: 0.70,
                precipitation: 0.5,
                windSpeed: 5.0,
                headwind: 0.0,
                crosswind: -2.0,
                conditionCode: "rain",
                symbolName: "cloud.rain"
            )
        ]
        let snapshot = try makeSnapshot(samples: samples)
        let obdSamples = Values.samples(pid: 0x46, values: [21.0, 23.0], unit: "°C")
            + Values.samples(pid: 0x0D, values: [60.0], unit: "km/h", sequenceOffset: 10)

        let summary = RouteAnalysisEnvironmentSummary.build(result: .available(snapshot), obdSamples: obdSamples)

        XCTAssertEqual(summary.phase, .available)
        XCTAssertEqual(summary.samplingStrategy, .everyFiveKilometers)
        XCTAssertEqual(summary.sampleCount, 3)
        XCTAssertEqual(summary.temperatureSource, .obdAmbient)
        XCTAssertEqual(try XCTUnwrap(summary.effectiveTemperatureCelsius), 22.0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(summary.obdAmbientCelsius), 22.0, accuracy: 0.001)
        XCTAssertEqual(summary.averageHumidityPercent, 70)
        XCTAssertEqual(try XCTUnwrap(summary.maxPrecipitationMillimetersPerHour), 2.4, accuracy: 0.001)
        XCTAssertTrue(summary.hasRain)
        XCTAssertEqual(try XCTUnwrap(summary.averageHeadwindMetersPerSecond), 2.0, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(summary.maxCrosswindMetersPerSecond), 3.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(summary.maxWindSpeedMetersPerSecond), 7.0, accuracy: 0.001)
        XCTAssertEqual(summary.dominantConditionCode, "rain")
        XCTAssertEqual(summary.dominantSymbolName, "cloud.rain")
        XCTAssertEqual(summary.attributionLegalURLString, RouteAnalysisEnvironmentSummary.defaultAttributionLegalURLString)
    }

    /// 責務: OBD 0x46 が存在しない場合は WeatherKit 気温の平均を使い、どちらも無ければ `.unavailable` になることを確かめます。
    func testAvailableSummaryFallsBackToWeatherKitOrUnavailableTemperature() throws {
        let withWeatherTemp = try makeSnapshot(samples: [
            makeSample(sequence: 0, temperature: 12.0),
            makeSample(sequence: 1, temperature: 14.0)
        ])
        let weatherOnly = RouteAnalysisEnvironmentSummary.build(result: .available(withWeatherTemp), obdSamples: nil)
        XCTAssertEqual(weatherOnly.temperatureSource, .weatherKit)
        XCTAssertEqual(try XCTUnwrap(weatherOnly.effectiveTemperatureCelsius), 13.0, accuracy: 0.001)
        XCTAssertNil(weatherOnly.obdAmbientCelsius)

        let withoutAnyTemp = try makeSnapshot(samples: [makeSample(sequence: 0, temperature: nil)])
        let unavailable = RouteAnalysisEnvironmentSummary.build(result: .available(withoutAnyTemp), obdSamples: nil)
        XCTAssertEqual(unavailable.temperatureSource, .unavailable)
        XCTAssertNil(unavailable.effectiveTemperatureCelsius)
    }

    /// 責務: 環境結果が `.unavailable` の場合は OBD 0x46 があっても気象ありにせず、理由と参考値のみ保持することを確かめます。
    func testUnavailableSummaryDoesNotFakeWeatherAvailabilityEvenWithOBDAmbient() throws {
        let obdSamples = Values.samples(pid: 0x46, values: [24.5], unit: "°C")

        let summary = RouteAnalysisEnvironmentSummary.build(
            result: .unavailable(.offlineOrFailed),
            obdSamples: obdSamples
        )

        XCTAssertEqual(summary.phase, .unavailable(.offlineOrFailed))
        XCTAssertEqual(summary.sampleCount, 0)
        XCTAssertNil(summary.samplingStrategy)
        XCTAssertNil(summary.effectiveTemperatureCelsius)
        XCTAssertEqual(summary.temperatureSource, .unavailable)
        XCTAssertEqual(try XCTUnwrap(summary.obdAmbientCelsius), 24.5, accuracy: 0.001)
        XCTAssertFalse(summary.hasRain)
    }

    /// 責務: 読込中サマリーが `.loading` 状態と非有限除外後の OBD 外気温参考値を保持することを確かめます。
    func testLoadingSummaryExcludesNonFiniteOBDValues() throws {
        let obdSamples = [
            RouteAnalysisTimelineSampleFixtures.sample(sequence: 0, observedAt: DrivingRouteTestValues.date(0), pid: 0x46, value: .nan, unit: "°C"),
            RouteAnalysisTimelineSampleFixtures.sample(sequence: 1, observedAt: DrivingRouteTestValues.date(1), pid: 0x46, value: 18.0, unit: "°C")
        ]

        let summary = RouteAnalysisEnvironmentSummary.loading(obdSamples: obdSamples)

        XCTAssertEqual(summary.phase, .loading)
        XCTAssertEqual(try XCTUnwrap(summary.obdAmbientCelsius), 18.0, accuracy: 0.001)
        XCTAssertNil(summary.effectiveTemperatureCelsius)
    }
}
