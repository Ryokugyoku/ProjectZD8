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

    /// 独自 PID コミュニティ投稿・信頼性報告シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能な投稿・信頼性報告シートの各軸寸法の単調性を確認します。
    func testPIDExplorerSubmissionSheetDimensionsAreMonotonicAndPositive() {
        assertDimensionsAreMonotonicAndPositive(
            minWidth: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMinWidth,
            idealWidth: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetIdealWidth,
            maxWidth: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMaxWidth,
            minHeight: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMinHeight,
            idealHeight: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetIdealHeight,
            maxHeight: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMaxHeight
        )
    }

    /// 車両諸元補完シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能な車両諸元補完シートの各軸寸法の単調性を確認します。
    func testSpecificationLookupSheetDimensionsAreMonotonicAndPositive() {
        assertDimensionsAreMonotonicAndPositive(
            minWidth: MacOSVehicleManagementMetrics.specificationLookupSheetMinWidth,
            idealWidth: MacOSVehicleManagementMetrics.specificationLookupSheetIdealWidth,
            maxWidth: MacOSVehicleManagementMetrics.specificationLookupSheetMaxWidth,
            minHeight: MacOSVehicleManagementMetrics.specificationLookupSheetMinHeight,
            idealHeight: MacOSVehicleManagementMetrics.specificationLookupSheetIdealHeight,
            maxHeight: MacOSVehicleManagementMetrics.specificationLookupSheetMaxHeight
        )
    }

    /// 全シートの最小寸法が親ウインドウ最小寸法および Detail 利用可能幅内に収まることを検証します。
    ///
    /// 責務: 親最小幅・最小高さおよび Detail 利用可能幅の収容条件を全対象シートで満たすことを確認します。
    func testSheetsMinimumSizeFitWithinAppShellMinimumWindow() {
        assertSheetFitsWithinAppShell(
            minWidth: MacOSVehicleManagementMetrics.pidExplorerSheetMinWidth,
            minHeight: MacOSVehicleManagementMetrics.pidExplorerSheetMinHeight
        )
        assertSheetFitsWithinAppShell(
            minWidth: MacOSVehicleManagementMetrics.pidSettingsSheetMinWidth,
            minHeight: MacOSVehicleManagementMetrics.pidSettingsSheetMinHeight
        )
        assertSheetFitsWithinAppShell(
            minWidth: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMinWidth,
            minHeight: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMinHeight
        )
        assertSheetFitsWithinAppShell(
            minWidth: MacOSVehicleManagementMetrics.specificationLookupSheetMinWidth,
            minHeight: MacOSVehicleManagementMetrics.specificationLookupSheetMinHeight
        )
    }

    /// PID 設定シートのサイドバー幅差し引き後も十分な一覧表示幅が残り、フィルタピッカー幅が整合することを検証します。
    ///
    /// 責務: サイドバー固定幅を除いた実用幅（400pt 以上）とフィルタピッカー幅範囲の妥当性を確認します。
    func testPIDSettingsSidebarAndFilterPickerFitContentWidth() {
        XCTAssertGreaterThan(MacOSVehicleManagementMetrics.pidSettingsSidebarWidth, 0)
        let contentWidth =
            MacOSVehicleManagementMetrics.pidSettingsSheetMinWidth
            - MacOSVehicleManagementMetrics.pidSettingsSidebarWidth

        XCTAssertGreaterThanOrEqual(contentWidth, 400)
        XCTAssertGreaterThan(MacOSVehicleManagementMetrics.pidSettingsFilterPickerMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSVehicleManagementMetrics.pidSettingsFilterPickerMinWidth,
            MacOSVehicleManagementMetrics.pidSettingsFilterPickerMaxWidth
        )
        XCTAssertLessThan(
            MacOSVehicleManagementMetrics.pidSettingsFilterPickerMaxWidth,
            contentWidth
        )
    }

    /// シートの幅・高さが正かつ min <= ideal <= max を満たすことを検証する補助メソッドです。
    ///
    /// 責務: 各軸の最小・標準・最大寸法の正値性と単調性を共通検証します。
    private func assertDimensionsAreMonotonicAndPositive(
        minWidth: CGFloat,
        idealWidth: CGFloat,
        maxWidth: CGFloat,
        minHeight: CGFloat,
        idealHeight: CGFloat,
        maxHeight: CGFloat,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertGreaterThan(minWidth, 0, file: file, line: line)
        XCTAssertLessThanOrEqual(minWidth, idealWidth, file: file, line: line)
        XCTAssertLessThanOrEqual(idealWidth, maxWidth, file: file, line: line)

        XCTAssertGreaterThan(minHeight, 0, file: file, line: line)
        XCTAssertLessThanOrEqual(minHeight, idealHeight, file: file, line: line)
        XCTAssertLessThanOrEqual(idealHeight, maxHeight, file: file, line: line)
    }

    /// シート最小寸法が親最小ウインドウおよび Detail 利用可能幅内に収まることを検証する補助メソッドです。
    ///
    /// 責務: 親最小幅・Detail 幅・親最小高さ・480pt 基準との収容整合を共通検証します。
    private func assertSheetFitsWithinAppShell(
        minWidth: CGFloat,
        minHeight: CGFloat,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth

        XCTAssertLessThanOrEqual(minWidth, MacOSAppShellMetrics.minimumWindowWidth, file: file, line: line)
        XCTAssertLessThanOrEqual(minWidth, availableDetailWidth, file: file, line: line)
        XCTAssertLessThanOrEqual(minHeight, MacOSAppShellMetrics.minimumWindowHeight, file: file, line: line)
        XCTAssertLessThanOrEqual(minHeight, 480, file: file, line: line)
    }
}
#endif
