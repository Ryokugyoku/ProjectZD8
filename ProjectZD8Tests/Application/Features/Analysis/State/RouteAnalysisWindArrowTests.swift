import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RouteAnalysisWindArrow` の風速整形・方位角丸め・風向成分分類・VoiceOver 補助文字列を検証します。
@MainActor
final class RouteAnalysisWindArrowTests: XCTestCase {
    /// 検証用の座標を返します。
    ///
    /// 責務: 有効な `GeoCoordinate` をアンラップして返します。
    private func makeCoordinate() throws -> GeoCoordinate {
        try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76))
    }

    /// 責務: 風速の整形と 359.6 度の丸め込み（0 度ラップ）および向かい風／追い風／横風分類を確認します。
    func testFormattingBearingAndFlowCategoryClassification() throws {
        let coordinate = try makeCoordinate()
        let locale = Locale(identifier: "en_US")

        let headwindArrow = RouteAnalysisWindArrow(
            id: 0,
            coordinate: coordinate,
            windFromDirectionDegrees: 179.6,
            windSpeedMetersPerSecond: 6.24,
            headwindMetersPerSecond: 4.5,
            crosswindMetersPerSecond: 1.0
        )
        XCTAssertEqual(headwindArrow.roundedToDirectionDegrees, 0)
        XCTAssertEqual(headwindArrow.formattedWindSpeed(locale: locale), "6.2 m/s")
        XCTAssertEqual(headwindArrow.windFlowCategoryKey, "analysis.route.environment.wind_arrow.headwind")
        XCTAssertEqual(headwindArrow.accessibilityDetailText(locale: locale), "6.2 m/s, 0°")

        let tailwindArrow = RouteAnalysisWindArrow(
            id: 1,
            coordinate: coordinate,
            windFromDirectionDegrees: 0,
            windSpeedMetersPerSecond: 3.0,
            headwindMetersPerSecond: -2.5,
            crosswindMetersPerSecond: 0.4
        )
        XCTAssertEqual(tailwindArrow.roundedToDirectionDegrees, 180)
        XCTAssertEqual(tailwindArrow.windFlowCategoryKey, "analysis.route.environment.wind_arrow.tailwind")
        XCTAssertEqual(tailwindArrow.accessibilityDetailText(locale: locale), "3.0 m/s, 180°")

        let crosswindArrow = RouteAnalysisWindArrow(
            id: 2,
            coordinate: coordinate,
            windFromDirectionDegrees: 90,
            windSpeedMetersPerSecond: 5.0,
            headwindMetersPerSecond: 0.0,
            crosswindMetersPerSecond: -4.2
        )
        XCTAssertEqual(crosswindArrow.roundedToDirectionDegrees, 270)
        XCTAssertEqual(crosswindArrow.windFlowCategoryKey, "analysis.route.environment.wind_arrow.crosswind")
    }

    /// 責務: 非有限風速や風向成分なし時に安全にフォールバックすることを確認します。
    func testNonFiniteSpeedAndCalmProjectionFallbacks() throws {
        let coordinate = try makeCoordinate()
        let locale = Locale(identifier: "en_US")
        let arrow = RouteAnalysisWindArrow(
            id: 9,
            coordinate: coordinate,
            windFromDirectionDegrees: 45,
            windSpeedMetersPerSecond: .nan,
            headwindMetersPerSecond: 0.01,
            crosswindMetersPerSecond: -0.01
        )

        XCTAssertNil(arrow.formattedWindSpeed(locale: locale))
        XCTAssertNil(arrow.windFlowCategoryKey)
        XCTAssertEqual(arrow.roundedToDirectionDegrees, 225)
        XCTAssertEqual(arrow.accessibilityDetailText(locale: locale), "225°")
    }
}
