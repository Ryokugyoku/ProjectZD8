#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// macOS 車両管理の独自 PID 探索・車両 PID 設定シート寸法定数の整合を検証します。
final class MacOSVehicleManagementMetricsTests: XCTestCase {
    /// 独自 PID 探索シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能な独自 PID 探索シートの各軸寸法の単調性を確認します。
    func testPIDExplorerSheetDimensionsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSVehicleManagementMetrics.pidExplorerSheetMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidExplorerSheetMinWidth,
            MacOSVehicleManagementMetrics.pidExplorerSheetIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidExplorerSheetIdealWidth,
            MacOSVehicleManagementMetrics.pidExplorerSheetMaxWidth
        )

        XCTAssertGreaterThan(MacOSVehicleManagementMetrics.pidExplorerSheetMinHeight, 0)
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidExplorerSheetMinHeight,
            MacOSVehicleManagementMetrics.pidExplorerSheetIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidExplorerSheetIdealHeight,
            MacOSVehicleManagementMetrics.pidExplorerSheetMaxHeight
        )
    }

    /// 車両 PID 設定シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能な車両 PID 設定シートの各軸寸法の単調性を確認します。
    func testPIDSettingsSheetDimensionsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSVehicleManagementMetrics.pidSettingsSheetMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidSettingsSheetMinWidth,
            MacOSVehicleManagementMetrics.pidSettingsSheetIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidSettingsSheetIdealWidth,
            MacOSVehicleManagementMetrics.pidSettingsSheetMaxWidth
        )

        XCTAssertGreaterThan(MacOSVehicleManagementMetrics.pidSettingsSheetMinHeight, 0)
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidSettingsSheetMinHeight,
            MacOSVehicleManagementMetrics.pidSettingsSheetIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidSettingsSheetIdealHeight,
            MacOSVehicleManagementMetrics.pidSettingsSheetMaxHeight
        )
    }

    /// 両シートの最小寸法が親ウインドウ最小寸法および Detail 利用可能幅内に収まることを検証します。
    ///
    /// 責務: Issue #94 の親最小幅・最小高さ収容条件を満たすことを確認します。
    func testSheetsMinimumSizeFitWithinAppShellMinimumWindow() {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth

        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidExplorerSheetMinWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidExplorerSheetMinWidth,
            availableDetailWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidExplorerSheetMinHeight,
            MacOSAppShellMetrics.minimumWindowHeight
        )
        XCTAssertLessThanOrEqual(MacOSVehicleManagementMetrics.pidExplorerSheetMinHeight, 480)

        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidSettingsSheetMinWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidSettingsSheetMinWidth,
            availableDetailWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidSettingsSheetMinHeight,
            MacOSAppShellMetrics.minimumWindowHeight
        )
        XCTAssertLessThanOrEqual(MacOSVehicleManagementMetrics.pidSettingsSheetMinHeight, 480)
    }

    /// PID 設定シートのサイドバー幅差し引き後も十分な一覧表示幅が残ることを検証します。
    ///
    /// 責務: サイドバー固定幅を除いた詳細領域が実用幅（400pt 以上）を確保することを確認します。
    func testPIDSettingsSidebarLeavesSufficientContentWidth() {
        XCTAssertGreaterThan(MacOSVehicleManagementMetrics.pidSettingsSidebarWidth, 0)
        let contentWidth =
            MacOSVehicleManagementMetrics.pidSettingsSheetMinWidth
            - MacOSVehicleManagementMetrics.pidSettingsSidebarWidth

        XCTAssertGreaterThanOrEqual(contentWidth, 400)
    }
}
#endif
