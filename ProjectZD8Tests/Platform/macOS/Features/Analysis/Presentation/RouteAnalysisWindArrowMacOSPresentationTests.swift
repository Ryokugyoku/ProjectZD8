#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// macOS Presentation における `RouteAnalysisWindArrow` から `RouteMapDirectionMarker` への変換を検証します。
@MainActor
final class RouteAnalysisWindArrowMacOSPresentationTests: XCTestCase {
    /// 責務: 風向矢印配列から方向角・風速ラベル・VoiceOver 方位角/風向成分キーが正しく写像されることを確かめます。
    func testDirectionMarkersMapSpeedBearingAndAccessibilityCategory() throws {
        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76))
        let arrows = [
            RouteAnalysisWindArrow(
                id: 0,
                coordinate: coordinate,
                windFromDirectionDegrees: 0,
                windSpeedMetersPerSecond: 6.2,
                headwindMetersPerSecond: 5.0
            ),
            RouteAnalysisWindArrow(
                id: 1,
                coordinate: coordinate,
                windFromDirectionDegrees: 180,
                windSpeedMetersPerSecond: 4.0,
                headwindMetersPerSecond: -3.0
            )
        ]

        let markers = RouteAnalysisWindArrow.directionMarkers(
            from: arrows,
            locale: Locale(identifier: "en_US")
        )

        XCTAssertEqual(markers.count, 2)
        XCTAssertEqual(markers[0].id, 0)
        XCTAssertEqual(markers[0].directionDegrees, 180, accuracy: 0.001)
        XCTAssertEqual(markers[0].speedLabel, "6.2 m/s")
        XCTAssertEqual(markers[0].accessibilityText, "6.2 m/s, 180°")
        XCTAssertEqual(markers[0].accessibilityCategoryKey, "analysis.route.environment.wind_arrow.headwind")

        XCTAssertEqual(markers[1].id, 1)
        XCTAssertEqual(markers[1].directionDegrees, 0, accuracy: 0.001)
        XCTAssertEqual(markers[1].speedLabel, "4.0 m/s")
        XCTAssertEqual(markers[1].accessibilityText, "4.0 m/s, 0°")
        XCTAssertEqual(markers[1].accessibilityCategoryKey, "analysis.route.environment.wind_arrow.tailwind")
    }

    /// 責務: 空配列では空を返し、横風・無風フォールバック・非有限風速（`NaN`）が正しく写像されることを確かめます。
    func testDirectionMarkersPreserveOrderAndHandleEmptyCrosswindAndCalmArrows() throws {
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(RouteAnalysisWindArrow.directionMarkers(from: [], locale: locale), [])

        let coordinate = try XCTUnwrap(GeoCoordinate(latitude: 35.68, longitude: 139.76))
        let arrows = [
            RouteAnalysisWindArrow(
                id: 0,
                coordinate: coordinate,
                windFromDirectionDegrees: 90,
                windSpeedMetersPerSecond: 5.5,
                headwindMetersPerSecond: 0.0,
                crosswindMetersPerSecond: 5.5
            ),
            RouteAnalysisWindArrow(
                id: 1,
                coordinate: coordinate,
                windFromDirectionDegrees: 270,
                windSpeedMetersPerSecond: 0.2,
                headwindMetersPerSecond: 0.01,
                crosswindMetersPerSecond: -0.02
            ),
            RouteAnalysisWindArrow(
                id: 2,
                coordinate: coordinate,
                windFromDirectionDegrees: 225,
                windSpeedMetersPerSecond: .nan,
                headwindMetersPerSecond: 0.01,
                crosswindMetersPerSecond: 0.02
            )
        ]

        let markers = RouteAnalysisWindArrow.directionMarkers(from: arrows, locale: locale)

        XCTAssertEqual(markers.map(\.id), [0, 1, 2])
        XCTAssertEqual(markers[0].coordinate, coordinate)
        XCTAssertEqual(markers[0].directionDegrees, 270, accuracy: 0.001)
        XCTAssertEqual(markers[0].speedLabel, "5.5 m/s")
        XCTAssertEqual(markers[0].accessibilityText, "5.5 m/s, 270°")
        XCTAssertEqual(markers[0].accessibilityCategoryKey, "analysis.route.environment.wind_arrow.crosswind")

        XCTAssertEqual(markers[1].directionDegrees, 90, accuracy: 0.001)
        XCTAssertEqual(markers[1].speedLabel, "0.2 m/s")
        XCTAssertEqual(markers[1].accessibilityText, "0.2 m/s, 90°")
        XCTAssertNil(markers[1].accessibilityCategoryKey)

        XCTAssertEqual(markers[2].directionDegrees, 45, accuracy: 0.001)
        XCTAssertNil(markers[2].speedLabel)
        XCTAssertEqual(markers[2].accessibilityText, "45°")
        XCTAssertNil(markers[2].accessibilityCategoryKey)
    }
}
#endif
