import Foundation
import XCTest
import ZD8DomainTestSupport
@testable import ProjectZD8
import ZD8Domain

/// 環境レイヤー分類・風向矢印・凡例・色分けカタログの規則を検証します。
@MainActor
final class RouteAnalysisEnvironmentLayerBuilderTests: XCTestCase {
    private typealias Fixtures = RouteAnalysisRouteTimelineFixtures

    /// 検証用の地図レイヤービルダーです。
    private let layerBuilder = RouteAnalysisMapLayerBuilder(
        legendBuilder: RouteAnalysisLegendBuilder(locale: Locale(identifier: "en_US"))
    )
    /// 検証用の選択肢カタログです。
    private let catalog = RouteAnalysisColorSourceCatalog()

    /// 環境サンプルを生成します。
    ///
    /// 責務: 任意の秒・距離・降水・風向風速を持つサンプルを返します。
    private func sample(
        sequence: Int,
        seconds: TimeInterval,
        distance: Double = 0,
        precipitation: Double? = nil,
        windSpeed: Double? = nil,
        windFrom: Double? = nil,
        headwind: Double? = nil,
        crosswind: Double? = nil
    ) -> DrivingEnvironmentSample {
        let projection = headwind.map {
            DrivingEnvironmentWindProjection(
                headwindMetersPerSecond: $0,
                crosswindMetersPerSecond: crosswind ?? 0,
                relativeAngleDegrees: 0
            )
        }
        return DrivingEnvironmentSample(
            sequence: sequence,
            coordinate: Fixtures.coordinates.point(x: Double(sequence) * 100, y: 0),
            observedAt: Fixtures.date(seconds),
            distanceFromStartMeters: distance,
            headingDegrees: 90,
            precipitationIntensityMillimetersPerHour: precipitation,
            windSpeedMetersPerSecond: windSpeed,
            windDirectionDegrees: windFrom,
            windProjection: projection
        )
    }

    /// 責務: 降水ありは風より優先して強雨・弱雨へ分類され、降水なし時は向かい風・追い風・穏やかの順で分類されることを確かめます。
    func testCategoryClassificationPrecedenceAndThresholds() {
        let heavyRainDespiteTailwind = sample(sequence: 0, seconds: 0, precipitation: 3.0, headwind: -5.0)
        let lightRain = sample(sequence: 1, seconds: 1, precipitation: 0.5, headwind: 7.0)
        let strongHeadwind = sample(sequence: 2, seconds: 2, precipitation: 0.0, headwind: 5.0)
        let tailwind = sample(sequence: 3, seconds: 3, precipitation: nil, headwind: -3.0)
        let calm = sample(sequence: 4, seconds: 4, precipitation: 0.0, headwind: 2.0)

        XCTAssertEqual(RouteAnalysisEnvironmentCategory.classify(heavyRainDespiteTailwind), .heavyRain)
        XCTAssertEqual(RouteAnalysisEnvironmentCategory.classify(lightRain), .lightRain)
        XCTAssertEqual(RouteAnalysisEnvironmentCategory.classify(strongHeadwind), .strongHeadwind)
        XCTAssertEqual(RouteAnalysisEnvironmentCategory.classify(tailwind), .tailwind)
        XCTAssertEqual(RouteAnalysisEnvironmentCategory.classify(calm), .clearOrCalm)
    }

    /// 責務: 強雨・強向かい風・追い風の各しきい値直前値（`2.99`, `4.99`, `-2.99`）が上位分類へ昇格しないことを確かめます。
    func testCategoryClassificationBoundariesJustBelowThresholds() {
        let justBelowHeavyRain = sample(sequence: 0, seconds: 0, precipitation: 2.99, headwind: 6.0)
        let justBelowStrongHeadwind = sample(sequence: 1, seconds: 1, precipitation: 0.0, headwind: 4.99)
        let justAboveTailwindThreshold = sample(sequence: 2, seconds: 2, precipitation: nil, headwind: -2.99)

        XCTAssertEqual(RouteAnalysisEnvironmentCategory.classify(justBelowHeavyRain), .lightRain)
        XCTAssertEqual(RouteAnalysisEnvironmentCategory.classify(justBelowStrongHeadwind), .clearOrCalm)
        XCTAssertEqual(RouteAnalysisEnvironmentCategory.classify(justAboveTailwindThreshold), .clearOrCalm)
    }

    /// 責務: 負の風速（`< 0`）や非有限値が風向矢印から除外され、風速 `0.0` は許可されることを確かめます。
    func testWindArrowsExcludeNegativeAndNonFiniteWindValues() throws {
        let samples = [
            sample(sequence: 0, seconds: 0, windSpeed: -0.1, windFrom: 90),
            sample(sequence: 1, seconds: 1, windSpeed: .nan, windFrom: 90),
            sample(sequence: 2, seconds: 2, windSpeed: 3.0, windFrom: .infinity),
            sample(sequence: 3, seconds: 3, windSpeed: 0.0, windFrom: 180)
        ]
        let snapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: ConnectionSessionID(),
                accountIdentifier: "acc",
                fetchedAt: Fixtures.date(10),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 300,
                samples: samples
            )
        )

        let arrows = RouteAnalysisEnvironmentLayerBuilder().windArrows(from: snapshot)
        XCTAssertEqual(arrows.count, 1)
        XCTAssertEqual(arrows[0].windSpeedMetersPerSecond, 0.0, accuracy: 0.001)
        XCTAssertEqual(arrows[0].windToDirectionDegrees, 0.0, accuracy: 0.001)
    }

    /// 責務: 風向矢印が吹いてくる方向を 0..<360 へ正規化し、風下方向 `(from + 180) mod 360` を算出することを確かめます。
    func testWindArrowNormalizesDirections() throws {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.0, longitude: 139.0))
        let wrappedNegative = RouteAnalysisWindArrow(
            id: 0,
            coordinate: coordinate,
            windFromDirectionDegrees: -90,
            windSpeedMetersPerSecond: 4.5
        )
        let wrappedOver = RouteAnalysisWindArrow(
            id: 1,
            coordinate: coordinate,
            windFromDirectionDegrees: 450,
            windSpeedMetersPerSecond: 3.0
        )

        XCTAssertEqual(wrappedNegative.windFromDirectionDegrees, 270, accuracy: 0.001)
        XCTAssertEqual(wrappedNegative.windToDirectionDegrees, 90, accuracy: 0.001)
        XCTAssertEqual(wrappedOver.windFromDirectionDegrees, 90, accuracy: 0.001)
        XCTAssertEqual(wrappedOver.windToDirectionDegrees, 270, accuracy: 0.001)
    }

    /// 責務: `.environment(snapshot)` で最近傍サンプル分類の線・`textKey` 付き凡例5件・有効サンプル由来の風向矢印が作られることを確かめます。
    func testLayerBuilderProducesEnvironmentLinesLegendAndWindArrows() throws {
        let timeline = Fixtures.timeline(segments: [(0..<6).map { Double($0) * 100 }])
        let samples = [
            sample(sequence: 0, seconds: 0, precipitation: 4.0, windSpeed: 6.0, windFrom: 90, headwind: 6.0, crosswind: 1.0),
            sample(sequence: 1, seconds: 4, precipitation: 0.0, windSpeed: 3.5, windFrom: 270, headwind: -3.5, crosswind: -0.5),
            sample(sequence: 2, seconds: 5, precipitation: 0.0, windSpeed: nil, windFrom: nil, headwind: 0.0)
        ]
        let snapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: ConnectionSessionID(),
                accountIdentifier: "acc",
                fetchedAt: Fixtures.date(10),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 500,
                samples: samples
            )
        )

        let layers = layerBuilder.layers(timeline: timeline, coloring: .environment(snapshot))

        XCTAssertTrue(layers.hasMatchedValues)
        XCTAssertEqual(
            Set(layers.lines.map(\.category)),
            [.environment(.heavyRain), .environment(.tailwind)]
        )
        XCTAssertEqual(layers.legend.count, 5)
        XCTAssertTrue(layers.legend.allSatisfy { $0.textKey != nil })
        XCTAssertEqual(layers.windArrows.count, 2)
        XCTAssertEqual(layers.windArrows[0].windToDirectionDegrees, 270, accuracy: 0.001)
        XCTAssertEqual(layers.windArrows[1].windToDirectionDegrees, 90, accuracy: 0.001)
    }

    /// 責務: 同時刻サンプルでも累積距離ベースで分類し、風向矢印は最大 10 件に制限されることを確かめます。
    func testDistanceFallbackAndMaxTenWindArrows() throws {
        let timeline = Fixtures.timeline(segments: [[0, 100, 900, 1_000]])
        let samples = (0..<10).map { index in
            sample(
                sequence: index,
                seconds: 0,
                distance: Double(index) * 120,
                precipitation: index >= 5 ? 1.0 : 0.0,
                windSpeed: 2.0,
                windFrom: 180,
                headwind: 0
            )
        }
        let snapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: ConnectionSessionID(),
                accountIdentifier: "acc",
                fetchedAt: Fixtures.date(10),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 1_000,
                samples: samples
            )
        )

        let layers = layerBuilder.layers(timeline: timeline, coloring: .environment(snapshot))

        XCTAssertEqual(
            Set(layers.lines.map(\.category)),
            [.environment(.clearOrCalm), .environment(.lightRain)]
        )
        XCTAssertEqual(layers.windArrows.count, 10)
    }

    /// 責務: 環境選択肢を含める場合、`.available` 時のみ有効となり未取得・失敗時は無効理由キーを持つことを確かめます。
    func testCatalogEnvironmentOptionAvailability() throws {
        let snapshot = try XCTUnwrap(
            DrivingEnvironmentSnapshot(
                sessionID: ConnectionSessionID(),
                accountIdentifier: "acc",
                fetchedAt: Fixtures.date(0),
                samplingStrategy: .everyFiveKilometers,
                totalDistanceMeters: 100,
                samples: [sample(sequence: 0, seconds: 0)]
            )
        )

        let enabledOptions = catalog.options(
            valueSeries: [:],
            overlays: [],
            environmentResult: .available(snapshot),
            includesEnvironmentOption: true
        )
        let unavailableOptions = catalog.options(
            valueSeries: [:],
            overlays: [],
            environmentResult: .unavailable(.notFetchedYet),
            includesEnvironmentOption: true
        )

        let enabledEnv = enabledOptions.first { $0.source == .environment }
        let disabledEnv = unavailableOptions.first { $0.source == .environment }
        XCTAssertEqual(enabledEnv?.isEnabled, true)
        XCTAssertNil(enabledEnv?.disabledReasonKey)
        XCTAssertEqual(disabledEnv?.isEnabled, false)
        XCTAssertEqual(disabledEnv?.disabledReasonKey, "analysis.route.environment.unavailable")
        XCTAssertNil(catalog.defaultSource(in: enabledOptions))
    }
}
