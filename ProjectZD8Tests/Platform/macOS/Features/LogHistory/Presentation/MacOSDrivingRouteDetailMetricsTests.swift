#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// macOS 走行ルート拡大シートの寸法定数と親ウインドウ最小寸法との整合を検証します。
final class MacOSDrivingRouteDetailMetricsTests: XCTestCase {
    /// 拡大シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能シートの各軸寸法の単調性を確認します。
    func testRouteSheetDimensionsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSDrivingRouteDetailMetrics.sheetMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSDrivingRouteDetailMetrics.sheetMinWidth,
            MacOSDrivingRouteDetailMetrics.sheetIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSDrivingRouteDetailMetrics.sheetIdealWidth,
            MacOSDrivingRouteDetailMetrics.sheetMaxWidth
        )

        XCTAssertGreaterThan(MacOSDrivingRouteDetailMetrics.sheetMinHeight, 0)
        XCTAssertLessThanOrEqual(
            MacOSDrivingRouteDetailMetrics.sheetMinHeight,
            MacOSDrivingRouteDetailMetrics.sheetIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSDrivingRouteDetailMetrics.sheetIdealHeight,
            MacOSDrivingRouteDetailMetrics.sheetMaxHeight
        )
    }

    /// 拡大シートの最小寸法が親ウインドウ最小寸法内に収まることを検証します。
    ///
    /// 責務: Issue #94 の親最小幅・最小高さおよび Detail 利用可能幅以内に収まることを確認します。
    func testRouteSheetMinimumSizeFitsWithinAppShellMinimumWindow() {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth

        XCTAssertLessThanOrEqual(
            MacOSDrivingRouteDetailMetrics.sheetMinWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSDrivingRouteDetailMetrics.sheetMinWidth,
            availableDetailWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSDrivingRouteDetailMetrics.sheetMinHeight,
            MacOSAppShellMetrics.minimumWindowHeight
        )
        XCTAssertLessThanOrEqual(MacOSDrivingRouteDetailMetrics.sheetMinHeight, 480)
    }

    /// カード内部の補助定数と注記最大幅がシート最小幅内に収まることを検証します。
    ///
    /// 責務: ルート詳細カードおよび拡大シート下部注記の寸法整合を確認します。
    func testRouteDetailCardInternalMetricsAreConsistent() {
        XCTAssertGreaterThan(MacOSDrivingRouteDetailMetrics.mapHeight, 0)
        XCTAssertGreaterThan(MacOSDrivingRouteDetailMetrics.sideColumnWidth, 0)
        XCTAssertGreaterThan(MacOSDrivingRouteDetailMetrics.statusMinHeight, 0)
        XCTAssertGreaterThan(MacOSDrivingRouteDetailMetrics.sheetNoticeMaxWidth, 0)
        XCTAssertLessThan(
            MacOSDrivingRouteDetailMetrics.sheetNoticeMaxWidth,
            MacOSDrivingRouteDetailMetrics.sheetMinWidth
        )
    }
}
#endif
