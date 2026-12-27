#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// macOS 交通規制データ管理シートの寸法定数と親ウインドウ最小寸法との整合を検証します。
final class MacOSRoadRegulationDataMetricsTests: XCTestCase {
    /// シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能な交通規制データ管理シートの各軸寸法の単調性を確認します。
    func testSheetDimensionsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSRoadRegulationDataMetrics.sheetMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSRoadRegulationDataMetrics.sheetMinWidth,
            MacOSRoadRegulationDataMetrics.sheetIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSRoadRegulationDataMetrics.sheetIdealWidth,
            MacOSRoadRegulationDataMetrics.sheetMaxWidth
        )

        XCTAssertGreaterThan(MacOSRoadRegulationDataMetrics.sheetMinHeight, 0)
        XCTAssertLessThanOrEqual(
            MacOSRoadRegulationDataMetrics.sheetMinHeight,
            MacOSRoadRegulationDataMetrics.sheetIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSRoadRegulationDataMetrics.sheetIdealHeight,
            MacOSRoadRegulationDataMetrics.sheetMaxHeight
        )
    }

    /// シートの最小寸法が親ウインドウ最小寸法および Detail 利用可能幅内に収まることを検証します。
    ///
    /// 責務: Issue #97 の最小高さ 480pt 以下および親最小幅・Detail 幅収容条件を確認します。
    func testSheetMinimumSizeFitsWithinAppShellMinimumWindow() {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth

        XCTAssertLessThanOrEqual(
            MacOSRoadRegulationDataMetrics.sheetMinWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSRoadRegulationDataMetrics.sheetMinWidth,
            availableDetailWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSRoadRegulationDataMetrics.sheetMinHeight,
            MacOSAppShellMetrics.minimumWindowHeight
        )
        XCTAssertLessThanOrEqual(MacOSRoadRegulationDataMetrics.sheetMinHeight, 480)
    }

    /// 見出しアイコン寸法が正かつシート最小寸法内に収まることを検証します。
    ///
    /// 責務: ヘッダーの補助レイアウト定数の妥当性を確認します。
    func testHeaderIconSizeIsPositiveAndFitsWithinSheet() {
        XCTAssertGreaterThan(MacOSRoadRegulationDataMetrics.headerIconSize, 0)
        XCTAssertLessThan(
            MacOSRoadRegulationDataMetrics.headerIconSize,
            MacOSRoadRegulationDataMetrics.sheetMinWidth
        )
        XCTAssertLessThan(
            MacOSRoadRegulationDataMetrics.headerIconSize,
            MacOSRoadRegulationDataMetrics.sheetMinHeight
        )
    }
}
#endif
