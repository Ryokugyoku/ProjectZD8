import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RouteAnalysisEnvironmentFormatter` の文言キー選択・数値書式・バッジ判定・風向要約を検証します。
@MainActor
final class RouteAnalysisEnvironmentFormatterTests: XCTestCase {
    private let formatter = RouteAnalysisEnvironmentFormatter(locale: Locale(identifier: "en_US"))

    /// テスト用の `RouteAnalysisEnvironmentSummary` を組み立てます。
    ///
    /// 責務: 任意のフェーズと気象値を持つサマリーを生成します。
    private func makeSummary(
        phase: RouteAnalysisEnvironmentSummary.Phase = .available,
        samplingStrategy: DrivingEnvironmentSamplingStrategy? = .everyFiveKilometers,
        effectiveTemperatureCelsius: Double? = nil,
        temperatureSource: DrivingEnvironmentTemperatureSource = .unavailable,
        obdAmbientCelsius: Double? = nil,
        averageHumidityPercent: Int? = nil,
        maxPrecipitationMillimetersPerHour: Double? = nil,
        hasRain: Bool = false,
        averageHeadwindMetersPerSecond: Double? = nil,
        maxCrosswindMetersPerSecond: Double? = nil,
        maxWindSpeedMetersPerSecond: Double? = nil,
        dominantConditionCode: String? = nil
    ) -> RouteAnalysisEnvironmentSummary {
        RouteAnalysisEnvironmentSummary(
            phase: phase,
            samplingStrategy: samplingStrategy,
            sampleCount: phase == .available ? 1 : 0,
            effectiveTemperatureCelsius: effectiveTemperatureCelsius,
            temperatureSource: temperatureSource,
            obdAmbientCelsius: obdAmbientCelsius,
            averageHumidityPercent: averageHumidityPercent,
            maxPrecipitationMillimetersPerHour: maxPrecipitationMillimetersPerHour,
            hasRain: hasRain,
            averageHeadwindMetersPerSecond: averageHeadwindMetersPerSecond,
            maxCrosswindMetersPerSecond: maxCrosswindMetersPerSecond,
            maxWindSpeedMetersPerSecond: maxWindSpeedMetersPerSecond,
            dominantConditionCode: dominantConditionCode,
            dominantSymbolName: nil,
            attributionLegalURLString: RouteAnalysisEnvironmentSummary.defaultAttributionLegalURLString
        )
    }

    /// 責務: 利用不可理由 6 種すべてのローカライズキーと再取得ボタン有無の判定を確かめます。
    func testUnavailableReasonKeysAndRetryButtonTitlesForAllReasons() {
        let expectations: [(SessionEnvironmentUnavailableReason, String, String?)] = [
            (.disabledBySettings, "analysis.route.environment.unavailable.disabled_by_settings", nil),
            (.noLocationTrack, "analysis.route.environment.unavailable.no_location_track", nil),
            (.notFetchedYet, "analysis.route.environment.unavailable.not_fetched_yet", "analysis.route.environment.action.fetch"),
            (.offlineOrFailed, "analysis.route.environment.unavailable.offline_or_failed", "analysis.route.environment.action.retry"),
            (.storageUnavailable, "analysis.route.environment.unavailable.storage_unavailable", nil),
            (.sessionNotFound, "analysis.route.environment.unavailable.session_not_found", nil)
        ]

        for (reason, expectedReasonKey, expectedRetryKey) in expectations {
            XCTAssertEqual(formatter.unavailableReasonKey(for: reason), expectedReasonKey)
            XCTAssertEqual(formatter.retryButtonTitleKey(for: reason), expectedRetryKey)
        }
    }

    /// 責務: `.loading` と `.unavailable` の非利用フェーズでは指標一覧が空になり、OBD 参考外気温だけが整形されることを確かめます。
    func testLoadingAndUnavailablePhasesProduceEmptyMetricsAndOptionalOBDReference() {
        let loadingSummary = RouteAnalysisEnvironmentSummary.loading(
            obdSamples: RouteAnalysisModelTestValues.samples(pid: 0x46, values: [21.5], unit: "°C")
        )
        let unavailableSummary = makeSummary(phase: .unavailable(.notFetchedYet), obdAmbientCelsius: nil)

        XCTAssertTrue(formatter.metricItems(for: loadingSummary).isEmpty)
        XCTAssertEqual(formatter.obdReferenceTemperatureText(for: loadingSummary), "21.5 °C")
        XCTAssertFalse(formatter.showsOBDTemperatureBadge(for: loadingSummary))

        XCTAssertTrue(formatter.metricItems(for: unavailableSummary).isEmpty)
        XCTAssertNil(formatter.obdReferenceTemperatureText(for: unavailableSummary))
    }

    /// 責務: OBD 外気温ソース時のみバッジを表示し、WeatherKit 時や非有限・未取得時は非表示にすることを確かめます。
    func testShowsOBDTemperatureBadgeOnlyForFiniteOBDAmbient() {
        let obdValid = makeSummary(effectiveTemperatureCelsius: 22.0, temperatureSource: .obdAmbient)
        let obdNaN = makeSummary(effectiveTemperatureCelsius: .nan, temperatureSource: .obdAmbient)
        let obdNil = makeSummary(effectiveTemperatureCelsius: nil, temperatureSource: .obdAmbient)
        let weatherKit = makeSummary(effectiveTemperatureCelsius: 22.0, temperatureSource: .weatherKit)
        let unavailable = makeSummary(effectiveTemperatureCelsius: 22.0, temperatureSource: .unavailable)

        XCTAssertTrue(formatter.showsOBDTemperatureBadge(for: obdValid))
        XCTAssertFalse(formatter.showsOBDTemperatureBadge(for: obdNaN))
        XCTAssertFalse(formatter.showsOBDTemperatureBadge(for: obdNil))
        XCTAssertFalse(formatter.showsOBDTemperatureBadge(for: weatherKit))
        XCTAssertFalse(formatter.showsOBDTemperatureBadge(for: unavailable))
    }

    /// 責務: 気温・湿度・降水・向かい風/追い風・横風・最大風速の整形と `.available` 指標配列順を確かめます。
    func testAvailableMetricItemsFormatAllMeasurementsAndBadgeInOrder() {
        let summary = makeSummary(
            phase: .available,
            effectiveTemperatureCelsius: 22.4,
            temperatureSource: .obdAmbient,
            averageHumidityPercent: 70,
            maxPrecipitationMillimetersPerHour: 2.4,
            hasRain: true,
            averageHeadwindMetersPerSecond: 3.1,
            maxCrosswindMetersPerSecond: -3.5,
            maxWindSpeedMetersPerSecond: 7.0
        )

        let items = formatter.metricItems(for: summary)

        XCTAssertEqual(
            items,
            [
                .init(
                    id: "temperature",
                    titleKey: "analysis.route.environment.temperature",
                    valueText: "22.4 °C",
                    badgeKey: "analysis.route.environment.badge.obd_ambient"
                ),
                .init(
                    id: "precipitation",
                    titleKey: "analysis.route.environment.precipitation",
                    valueText: "2.4 mm/h",
                    badgeKey: nil
                ),
                .init(
                    id: "humidity",
                    titleKey: "analysis.route.environment.humidity",
                    valueText: "70%",
                    badgeKey: nil
                ),
                .init(
                    id: "headwind",
                    titleKey: "analysis.route.environment.headwind",
                    valueText: "3.1 m/s",
                    badgeKey: nil
                ),
                .init(
                    id: "crosswind",
                    titleKey: "analysis.route.environment.crosswind",
                    valueText: "3.5 m/s",
                    badgeKey: nil
                ),
                .init(
                    id: "max_wind",
                    titleKey: "analysis.route.environment.max_wind_speed",
                    valueText: "7 m/s",
                    badgeKey: nil
                )
            ]
        )
    }

    /// 責務: WeatherKit 由来温度時・追い風時・非有限／未取得値時のフォーマット境界を確かめます。
    func testMeasurementFormattingHandlesTailwindBoundariesAndNonFiniteValues() {
        let tailwind = makeSummary(
            effectiveTemperatureCelsius: 18.0,
            temperatureSource: .weatherKit,
            averageHeadwindMetersPerSecond: -1.8
        )
        let thresholdTailwind = makeSummary(averageHeadwindMetersPerSecond: -0.05)
        let weakNegativeHeadwind = makeSummary(averageHeadwindMetersPerSecond: -0.04)
        let invalidValues = makeSummary(
            effectiveTemperatureCelsius: .infinity,
            averageHumidityPercent: nil,
            maxPrecipitationMillimetersPerHour: .nan,
            averageHeadwindMetersPerSecond: .nan,
            maxCrosswindMetersPerSecond: .infinity,
            maxWindSpeedMetersPerSecond: nil
        )

        XCTAssertEqual(formatter.temperatureText(for: tailwind), "18 °C")
        XCTAssertEqual(formatter.metricItems(for: tailwind).first?.badgeKey, nil)
        XCTAssertEqual(formatter.headwindPresentation(for: tailwind)?.labelKey, "analysis.route.environment.tailwind")
        XCTAssertEqual(formatter.headwindPresentation(for: tailwind)?.valueText, "1.8 m/s")
        XCTAssertEqual(
            formatter.headwindPresentation(for: thresholdTailwind)?.labelKey,
            "analysis.route.environment.tailwind"
        )
        XCTAssertEqual(
            formatter.headwindPresentation(for: weakNegativeHeadwind)?.labelKey,
            "analysis.route.environment.headwind"
        )

        XCTAssertNil(formatter.temperatureText(for: invalidValues))
        XCTAssertNil(formatter.humidityText(for: invalidValues))
        XCTAssertNil(formatter.precipitationText(for: invalidValues))
        XCTAssertNil(formatter.headwindPresentation(for: invalidValues))
        XCTAssertNil(formatter.crosswindText(for: invalidValues))
        XCTAssertNil(formatter.maxWindSpeedText(for: invalidValues))
    }

    /// 責務: 天気コードの全分類マッピングと未定義コード時の降水フォールバックを確かめます。
    func testConditionTitleKeyCoversAllWeatherCodesAndFallbacks() {
        let codeExpectations: [(String, String)] = [
            ("clear", "analysis.route.environment.condition.clear"),
            ("mostlyClear", "analysis.route.environment.condition.clear"),
            ("partlyCloudy", "analysis.route.environment.condition.partly_cloudy"),
            ("mostlyCloudy", "analysis.route.environment.condition.cloudy"),
            ("cloudy", "analysis.route.environment.condition.cloudy"),
            ("drizzle", "analysis.route.environment.condition.rain"),
            ("rain", "analysis.route.environment.condition.rain"),
            ("sunShowers", "analysis.route.environment.condition.rain"),
            ("heavyRain", "analysis.route.environment.condition.heavy_rain"),
            ("thunderstorms", "analysis.route.environment.condition.thunderstorm"),
            ("isolatedThunderstorms", "analysis.route.environment.condition.thunderstorm"),
            ("scatteredThunderstorms", "analysis.route.environment.condition.thunderstorm"),
            ("strongStorms", "analysis.route.environment.condition.thunderstorm"),
            ("snow", "analysis.route.environment.condition.snow"),
            ("heavySnow", "analysis.route.environment.condition.snow"),
            ("flurries", "analysis.route.environment.condition.snow"),
            ("sleet", "analysis.route.environment.condition.snow"),
            ("freezingRain", "analysis.route.environment.condition.snow"),
            ("freezingDrizzle", "analysis.route.environment.condition.snow"),
            ("wintryMix", "analysis.route.environment.condition.snow"),
            ("hail", "analysis.route.environment.condition.snow"),
            ("blizzard", "analysis.route.environment.condition.snow"),
            ("blowingSnow", "analysis.route.environment.condition.snow"),
            ("foggy", "analysis.route.environment.condition.fog"),
            ("haze", "analysis.route.environment.condition.fog"),
            ("smoky", "analysis.route.environment.condition.fog"),
            ("blowingDust", "analysis.route.environment.condition.fog"),
            ("windy", "analysis.route.environment.condition.windy"),
            ("breezy", "analysis.route.environment.condition.windy")
        ]

        for (code, expectedKey) in codeExpectations {
            XCTAssertEqual(formatter.conditionTitleKey(for: makeSummary(dominantConditionCode: code)), expectedKey)
        }

        XCTAssertEqual(
            formatter.conditionTitleKey(for: makeSummary(hasRain: true, dominantConditionCode: "unknown")),
            "analysis.route.environment.condition.rain"
        )
        XCTAssertEqual(
            formatter.conditionTitleKey(for: makeSummary(hasRain: false, dominantConditionCode: nil)),
            "analysis.route.environment.condition.observed"
        )
    }

    /// 責務: サンプリング戦略キー・風向矢印風速ラベル・風向矢印主成分要約キーの全分岐を確かめます。
    func testSamplingMethodWindSpeedLabelAndWindArrowSummaryKeys() throws {
        XCTAssertEqual(
            formatter.samplingMethodKey(for: .everyFiveKilometers),
            "analysis.route.environment.sampling.every_five_km"
        )
        XCTAssertEqual(
            formatter.samplingMethodKey(for: .tenEqualDivisions),
            "analysis.route.environment.sampling.ten_equal_divisions"
        )

        XCTAssertEqual(formatter.windSpeedLabel(for: 6.24), "6.2 m/s")
        XCTAssertEqual(formatter.windSpeedLabel(for: 6.0), "6 m/s")
        XCTAssertEqual(formatter.windSpeedLabel(for: .nan), "")
        XCTAssertEqual(formatter.windSpeedLabel(for: .infinity), "")

        let coord = try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76))
        let calm = RouteAnalysisWindArrow(
            id: 0, coordinate: coord, windFromDirectionDegrees: 0, windSpeedMetersPerSecond: 0.01,
            headwindMetersPerSecond: 0.04, crosswindMetersPerSecond: -0.04
        )
        let crosswindDominant = RouteAnalysisWindArrow(
            id: 1, coordinate: coord, windFromDirectionDegrees: 90, windSpeedMetersPerSecond: 5.0,
            headwindMetersPerSecond: 1.0, crosswindMetersPerSecond: -3.2
        )
        let crosswindOnly = RouteAnalysisWindArrow(
            id: 2, coordinate: coord, windFromDirectionDegrees: 90, windSpeedMetersPerSecond: 2.0,
            headwindMetersPerSecond: nil, crosswindMetersPerSecond: 1.5
        )
        let tailwindDominant = RouteAnalysisWindArrow(
            id: 3, coordinate: coord, windFromDirectionDegrees: 180, windSpeedMetersPerSecond: 4.0,
            headwindMetersPerSecond: -2.0, crosswindMetersPerSecond: 2.0
        )
        let headwindDominant = RouteAnalysisWindArrow(
            id: 4, coordinate: coord, windFromDirectionDegrees: 0, windSpeedMetersPerSecond: 4.0,
            headwindMetersPerSecond: 2.0, crosswindMetersPerSecond: 2.0
        )

        XCTAssertNil(formatter.windArrowDirectionSummaryKey(for: calm))
        XCTAssertEqual(formatter.windArrowDirectionSummaryKey(for: crosswindDominant), "analysis.route.environment.crosswind")
        XCTAssertEqual(formatter.windArrowDirectionSummaryKey(for: crosswindOnly), "analysis.route.environment.crosswind")
        XCTAssertEqual(formatter.windArrowDirectionSummaryKey(for: tailwindDominant), "analysis.route.environment.tailwind")
        XCTAssertEqual(formatter.windArrowDirectionSummaryKey(for: headwindDominant), "analysis.route.environment.headwind")
    }
}
