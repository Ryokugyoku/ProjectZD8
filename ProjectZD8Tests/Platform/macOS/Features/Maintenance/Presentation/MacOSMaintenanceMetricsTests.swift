#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// macOS 整備記録編集シートの寸法定数と親ウインドウ最小寸法との整合を検証します。
final class MacOSMaintenanceMetricsTests: XCTestCase {
    /// 整備編集シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能シートの各軸寸法の単調性を確認します。
    func testEditorSheetDimensionsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.editorSheetMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSMaintenanceMetrics.editorSheetMinWidth,
            MacOSMaintenanceMetrics.editorSheetIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSMaintenanceMetrics.editorSheetIdealWidth,
            MacOSMaintenanceMetrics.editorSheetMaxWidth
        )

        XCTAssertGreaterThan(MacOSMaintenanceMetrics.editorSheetMinHeight, 0)
        XCTAssertLessThanOrEqual(
            MacOSMaintenanceMetrics.editorSheetMinHeight,
            MacOSMaintenanceMetrics.editorSheetIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSMaintenanceMetrics.editorSheetIdealHeight,
            MacOSMaintenanceMetrics.editorSheetMaxHeight
        )
    }

    /// 整備編集シートの最小寸法が親ウインドウ最小寸法内に収まることを検証します。
    ///
    /// 責務: Issue #94 の親最小幅・最小高さおよび Detail 利用可能幅以内に収まることを確認します。
    func testEditorSheetMinimumSizeFitsWithinAppShellMinimumWindow() {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth

        XCTAssertLessThanOrEqual(
            MacOSMaintenanceMetrics.editorSheetMinWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSMaintenanceMetrics.editorSheetMinWidth,
            availableDetailWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSMaintenanceMetrics.editorSheetMinHeight,
            MacOSAppShellMetrics.minimumWindowHeight
        )
        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.editorSheetMinHeight, 480)
    }

    /// 編集フォームの固定部品幅がシート最小幅に対して破綻しないことを検証します。
    ///
    /// 責務: 入力ラベル列と数値欄および傷図の最大幅がシート最小幅に収まることを確認します。
    func testEditorInternalLayoutFitsWithinEditorSheetMinWidth() {
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.sidebarWidth, 0)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.detailMaxWidth, 0)
        XCTAssertLessThan(
            MacOSMaintenanceMetrics.fieldLabelWidth + MacOSMaintenanceMetrics.numberFieldWidth,
            MacOSMaintenanceMetrics.editorSheetMinWidth
        )
        XCTAssertLessThan(
            MacOSMaintenanceMetrics.diagramMaxWidth,
            MacOSMaintenanceMetrics.editorSheetMinWidth
        )
    }
}
#endif
