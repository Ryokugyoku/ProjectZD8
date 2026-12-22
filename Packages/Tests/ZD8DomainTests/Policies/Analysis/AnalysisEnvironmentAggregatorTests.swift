import Foundation
import XCTest
@testable import ZD8Domain

/// 天候フィルタ・環境集計・湿り空気密度・算出根拠・標高速度サンプルを検証します。
final class AnalysisEnvironmentAggregatorTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// `AnalysisWeatherFilter.all` と環境要約 `nil` 時のフィルタ判定を検証します。
    ///
    /// 責務: `.all` のみが `nil` 要約を通過させ、他の全フィルタは `nil` 要約を除外することを確かめます。
    func testWeatherFilterAllAndNilSummaryHandling() {
        XCTAssertEqual(AnalysisWeatherFilter.allCases.count, 6)
        XCTAssertTrue(AnalysisWeatherFilter.all.matches(summary: nil))

        for filter in AnalysisWeatherFilter.allCases where filter != .all {
            XCTAssertFalse(filter.matches(summary: nil), "Expected \(filter) to reject nil summary")
            XCTAssertEqual(filter.localizationKey, "analysis.weather_filter.\(filter.rawValue)")
        }
        XCTAssertEqual(AnalysisWeatherFilter.all.localizationKey, "analysis.weather_filter.all")
    }

    /// `.dryAndClear` と `.rainOrWet` の境界値および湿潤系天気状態コードを検証します。
    ///
    /// 責務: 降水フラグ・湿度 0.80 境界・天気コード部分一致が仕様どおりに分類されることを確かめます。
    func testWeatherFilterDryAndClearAndRainOrWetBoundaries() {
        let drySummary = AnalysisEnvironmentSessionSummary(
            maxHumidityRatio: 0.799,
            hasPrecipitation: false,
            maxWindSpeedMetersPerSecond: 7.99,
            maxCrosswindMagnitudeMetersPerSecond: 7.99,
            dominantConditionCode: "clear"
        )
        XCTAssertTrue(AnalysisWeatherFilter.dryAndClear.matches(summary: drySummary))
        XCTAssertFalse(AnalysisWeatherFilter.rainOrWet.matches(summary: drySummary))

        let highHumidityBoundary = AnalysisEnvironmentSessionSummary(
            maxHumidityRatio: 0.80,
            hasPrecipitation: false,
            dominantConditionCode: "clear"
        )
        XCTAssertTrue(AnalysisWeatherFilter.rainOrWet.matches(summary: highHumidityBoundary))
        XCTAssertFalse(AnalysisWeatherFilter.dryAndClear.matches(summary: highHumidityBoundary))

        let rainyFlag = AnalysisEnvironmentSessionSummary(hasPrecipitation: true)
        XCTAssertTrue(AnalysisWeatherFilter.rainOrWet.matches(summary: rainyFlag))
        XCTAssertFalse(AnalysisWeatherFilter.dryAndClear.matches(summary: rainyFlag))

        for wetCode in ["rain", "LightRain", " drizzle ", "Thunderstorm", "HeavySnow", "sleet", "hail", "wintryMix", "flurries", "fog"] {
            let summary = AnalysisEnvironmentSessionSummary(dominantConditionCode: wetCode)
            XCTAssertTrue(AnalysisWeatherFilter.rainOrWet.matches(summary: summary), "Expected wet for \(wetCode)")
            XCTAssertFalse(AnalysisWeatherFilter.dryAndClear.matches(summary: summary))
        }

        let nanHumidity = AnalysisEnvironmentSessionSummary(maxHumidityRatio: .nan, dominantConditionCode: "   ")
        XCTAssertFalse(AnalysisWeatherFilter.rainOrWet.matches(summary: nanHumidity))
        XCTAssertTrue(AnalysisWeatherFilter.dryAndClear.matches(summary: nanHumidity))
    }

    /// `.strongWind`・`.lowTemperature`・`.highTemperature` の境界値および非有限値除外を検証します。
    ///
    /// 責務: 8.0 m/s、10.0°C、30.0°C の各境界および `NaN` / `nil` 除外を確かめます。
    func testWeatherFilterStrongWindAndTemperatureBoundaries() {
        let justBelowWind = AnalysisEnvironmentSessionSummary(
            maxWindSpeedMetersPerSecond: 7.99,
            maxCrosswindMagnitudeMetersPerSecond: 7.99
        )
        XCTAssertFalse(AnalysisWeatherFilter.strongWind.matches(summary: justBelowWind))

        let exactWind = AnalysisEnvironmentSessionSummary(maxWindSpeedMetersPerSecond: 8.0)
        let exactCrosswind = AnalysisEnvironmentSessionSummary(maxCrosswindMagnitudeMetersPerSecond: 8.0)
        XCTAssertTrue(AnalysisWeatherFilter.strongWind.matches(summary: exactWind))
        XCTAssertTrue(AnalysisWeatherFilter.strongWind.matches(summary: exactCrosswind))
        XCTAssertFalse(AnalysisWeatherFilter.dryAndClear.matches(summary: exactWind))

        let lowTempMatch = AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: 9.99)
        let lowTempBoundary = AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: 10.0)
        XCTAssertTrue(AnalysisWeatherFilter.lowTemperature.matches(summary: lowTempMatch))
        XCTAssertFalse(AnalysisWeatherFilter.lowTemperature.matches(summary: lowTempBoundary))

        let highTempBelow = AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: 29.99)
        let highTempBoundary = AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: 30.0)
        XCTAssertFalse(AnalysisWeatherFilter.highTemperature.matches(summary: highTempBelow))
        XCTAssertTrue(AnalysisWeatherFilter.highTemperature.matches(summary: highTempBoundary))

        let nonFinite = AnalysisEnvironmentSessionSummary(
            averageTemperatureCelsius: .nan,
            maxWindSpeedMetersPerSecond: .infinity
        )
        XCTAssertFalse(AnalysisWeatherFilter.lowTemperature.matches(summary: nonFinite))
        XCTAssertFalse(AnalysisWeatherFilter.highTemperature.matches(summary: nonFinite))
        XCTAssertFalse(AnalysisWeatherFilter.strongWind.matches(summary: nonFinite))
    }

    /// 湿り空気密度の標準状態物理精度および極低温・異常値ガードを検証します。
    ///
    /// 責務: 15°C / 1013.25hPa / 0%RH で ~1.225 kg/m³、湿度上昇で密度低下、極値・非有限値で `nil` を確かめます。
    func testMoistAirDensityPhysicalPrecisionAndGuards() throws {
        let standard = try XCTUnwrap(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 15.0,
                humidityRatio: 0.0,
                pressureHectopascals: 1013.25
            )
        )
        XCTAssertEqual(standard, 1.225, accuracy: 0.001)

        let humid = try XCTUnwrap(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 15.0,
                humidityRatio: 1.0,
                pressureHectopascals: 1013.25
            )
        )
        XCTAssertLessThan(humid, standard)

        // 定義域内境界（-99.9°C, 99.9°C）は計算可能、範囲外（<= -100°C, >= 100°C）や非正気圧は nil
        XCTAssertNotNil(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: -99.9,
                humidityRatio: 0.5,
                pressureHectopascals: 1000.0
            )
        )
        XCTAssertNil(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: -100.0,
                humidityRatio: 0.5,
                pressureHectopascals: 1013.25
            )
        )
        XCTAssertNil(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: -150.0,
                humidityRatio: 0.5,
                pressureHectopascals: 1013.25
            )
        )
        XCTAssertNil(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 100.0,
                humidityRatio: 0.5,
                pressureHectopascals: 1013.25
            )
        )
        XCTAssertNil(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 20.0,
                humidityRatio: 0.5,
                pressureHectopascals: 0.0
            )
        )
        XCTAssertNil(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: .nan,
                humidityRatio: 0.5,
                pressureHectopascals: 1013.25
            )
        )
        XCTAssertNil(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 20.0,
                humidityRatio: nil,
                pressureHectopascals: 1013.25
            )
        )
    }

    /// 湿り空気密度算出における相対湿度範囲外クランプと飽和水蒸気圧超過時の乾燥分圧下限クランプを検証します。
    ///
    /// 責務: `-0.1` / `1.2` の湿度クランプ一致、および高湿・低圧時に `dryPressure` が 0 未満にならないことを確かめます。
    func testMoistAirDensityHumidityAndDryPressureClamping() throws {
        let dryExact = try XCTUnwrap(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 20.0,
                humidityRatio: 0.0,
                pressureHectopascals: 1013.25
            )
        )
        let negativeHumidity = try XCTUnwrap(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 20.0,
                humidityRatio: -0.1,
                pressureHectopascals: 1013.25
            )
        )
        XCTAssertEqual(negativeHumidity, dryExact, accuracy: 1e-12)

        let saturatedExact = try XCTUnwrap(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 20.0,
                humidityRatio: 1.0,
                pressureHectopascals: 1013.25
            )
        )
        let overSaturatedHumidity = try XCTUnwrap(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 20.0,
                humidityRatio: 1.2,
                pressureHectopascals: 1013.25
            )
        )
        XCTAssertEqual(overSaturatedHumidity, saturatedExact, accuracy: 1e-12)

        // 80°C で飽和水蒸気圧 (~473.6 hPa) > 全圧 100 hPa のとき乾燥分圧は 0 にクランプされ正密度を返す
        let vaporDominated = try XCTUnwrap(
            AnalysisEnvironmentAggregator.moistAirDensity(
                temperatureCelsius: 80.0,
                humidityRatio: 1.0,
                pressureHectopascals: 100.0
            )
        )
        XCTAssertEqual(vaporDominated, 0.291550, accuracy: 1e-5)
    }

    /// WeatherKit 全 8 項目集計・単位ベクトル風向平均・OBD 外気温優先を検証します。
    ///
    /// 責務: 350° と 10° の風向平均が 0° 付近になること、8 項目すべてが観測集合へ記録されることを確かめます。
    func testSummarizeAllEightMetricsVectorWindAndOBDPriority() throws {
        let s0 = try makeSample(
            sequence: 0,
            temp: 20.0,
            humidity: 0.40,
            pressure: 1010.0,
            precip: 0.0,
            windSpeed: 3.0,
            windDir: 350.0,
            condition: "clear",
            symbol: "sun.max",
            headwind: 2.0,
            crosswind: -1.5
        )
        let s1 = try makeSample(
            sequence: 1,
            temp: 24.0,
            humidity: 0.60,
            pressure: 1020.0,
            precip: 1.5,
            windSpeed: 5.0,
            windDir: 10.0,
            condition: "rain",
            symbol: "cloud.rain",
            headwind: 4.0,
            crosswind: 3.5
        )
        let snapshot = try makeSnapshot(samples: [s0, s1])

        let summary = AnalysisEnvironmentAggregator.summarize(snapshot: snapshot, obdAmbientCelsius: nil)
        XCTAssertEqual(summary.sampleCount, 2)
        XCTAssertEqual(try XCTUnwrap(summary.averageTemperatureCelsius), 22.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(summary.averageHumidityRatio), 0.50, accuracy: 1e-9)
        XCTAssertEqual(summary.maxHumidityRatio, 0.60)
        XCTAssertEqual(try XCTUnwrap(summary.averagePressureHectopascals), 1015.0, accuracy: 1e-9)
        XCTAssertEqual(summary.maxPrecipitationIntensityMillimetersPerHour, 1.5)
        XCTAssertTrue(summary.hasPrecipitation)
        XCTAssertEqual(try XCTUnwrap(summary.averageWindSpeedMetersPerSecond), 4.0, accuracy: 1e-9)
        XCTAssertEqual(summary.maxWindSpeedMetersPerSecond, 5.0)
        let dir = try XCTUnwrap(summary.dominantWindDirectionDegrees)
        XCTAssertLessThan(min(dir, 360.0 - dir), 1e-6)
        XCTAssertEqual(try XCTUnwrap(summary.averageHeadwindMetersPerSecond), 3.0, accuracy: 1e-9)
        XCTAssertEqual(summary.maxCrosswindMagnitudeMetersPerSecond, 3.5)
        // 同数時は辞書順最小（"clear" < "rain"）
        XCTAssertEqual(summary.dominantConditionCode, "clear")
        XCTAssertEqual(summary.dominantSymbolName, "cloud.rain")
        XCTAssertEqual(try XCTUnwrap(summary.airDensityKilogramsPerCubicMeter), 1.191939, accuracy: 1e-5)
        XCTAssertEqual(summary.observedMetrics, Set(AnalysisWeatherMetricKind.allCases))

        // OBD 外気温が渡された場合は WeatherKit より優先される
        let withOBD = AnalysisEnvironmentAggregator.summarize(snapshot: snapshot, obdAmbientCelsius: 15.0)
        XCTAssertEqual(try XCTUnwrap(withOBD.averageTemperatureCelsius), 15.0, accuracy: 1e-9)

        // 0° と 180° が打ち消し合う場合、代表風向は nil になる
        let cancelA = try makeSample(sequence: 0, windDir: 0.0)
        let cancelB = try makeSample(sequence: 1, windDir: 180.0)
        let cancelled = AnalysisEnvironmentAggregator.summarize(snapshot: try makeSnapshot(samples: [cancelA, cancelB]))
        XCTAssertNil(cancelled.dominantWindDirectionDegrees)
    }

    /// 複数セッションの天候フィルタ適用横断集計・空入力・全欠損時の安全性を検証します。
    ///
    /// 責務: 空辞書・全欠損スナップショットでも例外や NaN を出さず、フィルタ一致セッションのみを統合集計することを確かめます。
    func testAggregateFilteringEmptyAndAllMissingSamplesSafely() throws {
        let emptyAggregate = AnalysisEnvironmentAggregator.aggregate(snapshots: [:], filter: .all)
        XCTAssertEqual(emptyAggregate.totalSnapshotCount, 0)
        XCTAssertEqual(emptyAggregate.matchedSessionCount, 0)
        XCTAssertEqual(emptyAggregate.totalSampleCount, 0)
        XCTAssertNil(emptyAggregate.averageTemperatureCelsius)
        XCTAssertNil(emptyAggregate.averageAirDensityKilogramsPerCubicMeter)
        XCTAssertTrue(emptyAggregate.availableWeatherMetrics.isEmpty)
        XCTAssertTrue(emptyAggregate.matchedSummariesBySessionID.isEmpty)

        let idMissing = ConnectionSessionID()
        let idWarm = ConnectionSessionID()
        let idCold = ConnectionSessionID()

        let missingSnapshot = try makeSnapshot(sessionID: idMissing, samples: [try makeSample(sequence: 0)])
        let warmSnapshot = try makeSnapshot(
            sessionID: idWarm,
            samples: [try makeSample(sequence: 0, temp: 32.0, humidity: 0.5, pressure: 1008.0, precip: 0.0, windSpeed: 2.0)]
        )
        let coldSnapshot = try makeSnapshot(
            sessionID: idCold,
            samples: [try makeSample(sequence: 0, temp: 5.0, humidity: 0.9, pressure: 1022.0, precip: 2.0, windSpeed: 4.0)]
        )

        let missingOnly = AnalysisEnvironmentAggregator.aggregate(
            snapshots: [idMissing: missingSnapshot],
            filter: .all
        )
        XCTAssertEqual(missingOnly.matchedSessionCount, 1)
        XCTAssertNil(missingOnly.averageTemperatureCelsius)
        XCTAssertNil(missingOnly.averageAirDensityKilogramsPerCubicMeter)
        XCTAssertTrue(missingOnly.availableWeatherMetrics.isEmpty)

        let highTempAgg = AnalysisEnvironmentAggregator.aggregate(
            snapshots: [idMissing: missingSnapshot, idWarm: warmSnapshot, idCold: coldSnapshot],
            filter: .highTemperature
        )
        XCTAssertEqual(highTempAgg.appliedFilter, .highTemperature)
        XCTAssertEqual(highTempAgg.totalSnapshotCount, 3)
        XCTAssertEqual(highTempAgg.matchedSessionCount, 1)
        XCTAssertEqual(highTempAgg.minimumTemperatureCelsius, 32.0)
        XCTAssertEqual(highTempAgg.maximumTemperatureCelsius, 32.0)
        XCTAssertEqual(highTempAgg.precipitationSessionCount, 0)
        XCTAssertEqual(Set(highTempAgg.matchedSummariesBySessionID.keys), [idWarm])

        // obdAmbientBySessionID が WeatherKit 外気温 (32°C) を 8°C へ上書きしフィルタ結果が切り替わること
        let obdOverrideHigh = AnalysisEnvironmentAggregator.aggregate(
            snapshots: [idWarm: warmSnapshot],
            obdAmbientBySessionID: [idWarm: 8.0],
            filter: .highTemperature
        )
        XCTAssertEqual(obdOverrideHigh.matchedSessionCount, 0)

        let obdOverrideLow = AnalysisEnvironmentAggregator.aggregate(
            snapshots: [idWarm: warmSnapshot],
            obdAmbientBySessionID: [idWarm: 8.0],
            filter: .lowTemperature
        )
        XCTAssertEqual(obdOverrideLow.matchedSessionCount, 1)
        XCTAssertEqual(try XCTUnwrap(obdOverrideLow.averageTemperatureCelsius), 8.0, accuracy: 1e-9)
    }

    /// `CalculationEvidenceDescriptor` と `AnalysisWeatherMetricKind` の不変条件を検証します。
    ///
    /// 責務: 16進コード書式、負サンプル数の 0 クランプ、8 種気象指標のローカライズキーを確かめます。
    func testEvidenceDescriptorAndWeatherMetricKindInvariants() {
        XCTAssertEqual(AnalysisWeatherMetricKind.allCases.count, 8)
        for kind in AnalysisWeatherMetricKind.allCases {
            XCTAssertEqual(kind.localizationKey, "analysis.weather_metric.\(kind.rawValue)")
        }

        let pidRef = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x01, pid: 0x5C),
            label: "obd.pid.01.5C.name"
        )
        XCTAssertEqual(pidRef.hexCode, "01/5C")

        let descriptor = CalculationEvidenceDescriptor(
            title: "analysis.title",
            usedPIDs: [pidRef],
            usedWeatherMetrics: [.temperatureCelsius, .pressureHectopascals],
            extractionConditions: ["cond1"],
            formulaExpression: "x = y",
            referenceThresholds: [.init(label: "limit", valueText: "100")],
            sampleCount: -10,
            limitations: ["limit1"]
        )
        XCTAssertEqual(descriptor.sampleCount, 0)
        XCTAssertEqual(descriptor.usedPIDs, [pidRef])
    }

    /// `SessionElevationSpeedSample` の正常境界と異常値拒否を検証します。
    ///
    /// 責務: 連番・座標・標高と垂直精度の組・速度の不変条件が正しく機能することを確かめます。
    func testSessionElevationSpeedSampleInvariantsAndRejections() {
        XCTAssertNotNil(makeElevationSample(seq: 0, lat: -90.0, lon: 180.0, alt: nil, acc: nil, speed: 0.0))
        XCTAssertNotNil(makeElevationSample(seq: 5, lat: 35.0, lon: 139.0, alt: 120.5, acc: 0.0, speed: nil))

        XCTAssertNil(makeElevationSample(seq: -1, lat: 35.0, lon: 139.0, alt: nil, acc: nil, speed: 10.0))
        XCTAssertNil(makeElevationSample(seq: 0, lat: 90.1, lon: 139.0, alt: nil, acc: nil, speed: 10.0))
        XCTAssertNil(makeElevationSample(seq: 0, lat: 35.0, lon: -180.1, alt: nil, acc: nil, speed: 10.0))
        XCTAssertNil(makeElevationSample(seq: 0, lat: 35.0, lon: 139.0, alt: 100.0, acc: nil, speed: 10.0))
        XCTAssertNil(makeElevationSample(seq: 0, lat: 35.0, lon: 139.0, alt: nil, acc: 5.0, speed: 10.0))
        XCTAssertNil(makeElevationSample(seq: 0, lat: 35.0, lon: 139.0, alt: 100.0, acc: -0.1, speed: 10.0))
        XCTAssertNil(makeElevationSample(seq: 0, lat: 35.0, lon: 139.0, alt: nil, acc: nil, speed: -0.01))
        XCTAssertNil(makeElevationSample(seq: 0, lat: 35.0, lon: 139.0, alt: nil, acc: nil, speed: .nan))
    }

    /// テスト用の `SessionElevationSpeedSample` を生成します。
    ///
    /// 責務: 不変条件テスト用に各属性を短く渡してサンプルを生成します。
    private func makeElevationSample(
        seq: Int64,
        lat: Double,
        lon: Double,
        alt: Double?,
        acc: Double?,
        speed: Double?
    ) -> SessionElevationSpeedSample? {
        SessionElevationSpeedSample(
            sequence: seq,
            observedAt: baseDate,
            latitude: lat,
            longitude: lon,
            altitudeMeters: alt,
            verticalAccuracyMeters: acc,
            speedMetersPerSecond: speed
        )
    }

    /// テスト用の `DrivingEnvironmentSample` を生成します。
    ///
    /// 責務: 任意の気象項目だけを指定してテスト用サンプルを構築します。
    private func makeSample(
        sequence: Int,
        temp: Double? = nil,
        humidity: Double? = nil,
        pressure: Double? = nil,
        precip: Double? = nil,
        windSpeed: Double? = nil,
        windDir: Double? = nil,
        condition: String? = nil,
        symbol: String? = nil,
        headwind: Double? = nil,
        crosswind: Double? = nil
    ) throws -> DrivingEnvironmentSample {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.6812, longitude: 139.7671))
        let projection: DrivingEnvironmentWindProjection? = if let headwind, let crosswind {
            DrivingEnvironmentWindProjection(
                headwindMetersPerSecond: headwind,
                crosswindMetersPerSecond: crosswind,
                relativeAngleDegrees: 45.0
            )
        } else {
            nil
        }
        return DrivingEnvironmentSample(
            sequence: sequence,
            coordinate: coordinate,
            observedAt: baseDate.addingTimeInterval(TimeInterval(sequence * 60)),
            distanceFromStartMeters: Double(sequence) * 1_000.0,
            headingDegrees: 0.0,
            temperatureCelsius: temp,
            humidityRatio: humidity,
            pressureHectopascals: pressure,
            precipitationIntensityMillimetersPerHour: precip,
            windSpeedMetersPerSecond: windSpeed,
            windDirectionDegrees: windDir,
            conditionCode: condition,
            symbolName: symbol,
            windProjection: projection
        )
    }

    /// テスト用の `DrivingEnvironmentSnapshot` を生成します。
    ///
    /// 責務: 1 セッション分の妥当な環境スナップショットを構築します。
    private func makeSnapshot(
        sessionID: ConnectionSessionID = ConnectionSessionID(),
        samples: [DrivingEnvironmentSample]
    ) throws -> DrivingEnvironmentSnapshot {
        try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: sessionID,
                accountIdentifier: "acc-1",
                fetchedAt: baseDate,
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 5_000.0,
                samples: samples
            )
        )
    }
}
