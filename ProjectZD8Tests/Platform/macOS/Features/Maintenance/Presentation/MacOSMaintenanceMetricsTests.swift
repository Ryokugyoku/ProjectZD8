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

    /// 記録の始め方シートおよび部品別履歴シートの寸法が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: Issue #97 で可変化した補助シート 2 件の寸法単調性を確認します。
    func testEntryAndHistorySheetDimensionsAreMonotonicAndPositive() {
        assertDimensionsAreMonotonicAndPositive(
            minWidth: MacOSMaintenanceMetrics.entrySheetMinWidth,
            idealWidth: MacOSMaintenanceMetrics.entrySheetIdealWidth,
            maxWidth: MacOSMaintenanceMetrics.entrySheetMaxWidth,
            minHeight: MacOSMaintenanceMetrics.entrySheetMinHeight,
            idealHeight: MacOSMaintenanceMetrics.entrySheetIdealHeight,
            maxHeight: MacOSMaintenanceMetrics.entrySheetMaxHeight
        )
        assertDimensionsAreMonotonicAndPositive(
            minWidth: MacOSMaintenanceMetrics.historySheetMinWidth,
            idealWidth: MacOSMaintenanceMetrics.historySheetIdealWidth,
            maxWidth: MacOSMaintenanceMetrics.historySheetMaxWidth,
            minHeight: MacOSMaintenanceMetrics.historySheetMinHeight,
            idealHeight: MacOSMaintenanceMetrics.historySheetIdealHeight,
            maxHeight: MacOSMaintenanceMetrics.historySheetMaxHeight
        )
    }

    /// 記録の始め方シートおよび部品別履歴シートの最小寸法が親ウインドウ最小寸法内に収まることを検証します。
    ///
    /// 責務: 補助シート 2 件が親最小幅・Detail 利用可能幅・最小高さ 480pt 以内に収まることを確認します。
    func testEntryAndHistorySheetsMinimumSizeFitWithinAppShellMinimumWindow() {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth

        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.entrySheetMinWidth, MacOSAppShellMetrics.minimumWindowWidth)
        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.entrySheetMinWidth, availableDetailWidth)
        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.entrySheetMinHeight, MacOSAppShellMetrics.minimumWindowHeight)
        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.entrySheetMinHeight, 480)

        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.historySheetMinWidth, MacOSAppShellMetrics.minimumWindowWidth)
        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.historySheetMinWidth, availableDetailWidth)
        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.historySheetMinHeight, MacOSAppShellMetrics.minimumWindowHeight)
        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.historySheetMinHeight, 480)
    }

    /// 整備画面の補助定数（サムネイル・傷図・チェック・チップ）が妥当な不変条件を満たすことを検証します。
    ///
    /// 責務: 既存の公開レイアウト定数が正値かつ包含関係を維持することを確認します。
    func testAuxiliaryMaintenanceConstantsMaintainInvariants() {
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.linkedPhotoSize, 0)
        XCTAssertLessThan(MacOSMaintenanceMetrics.linkedPhotoSize, MacOSMaintenanceMetrics.photoThumbnailSize)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.partSelectorHeight, 0)
        XCTAssertLessThan(MacOSMaintenanceMetrics.partSelectorHeight, MacOSMaintenanceMetrics.historySheetMinHeight)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.checkButtonSize, 0)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.stepValueWidth, 0)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.diagramAspectRatio, 0)
        XCTAssertLessThan(MacOSMaintenanceMetrics.diagramAspectRatio, 1)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.overviewDiagramMaxWidth, 0)
        XCTAssertLessThanOrEqual(MacOSMaintenanceMetrics.overviewDiagramMaxWidth, MacOSMaintenanceMetrics.diagramMaxWidth)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.diagramRegionCornerRadius, 0)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.diagramBodyCornerRadius, 0)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.diagramBodyX, 0)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.diagramBodyWidth, 0)
        XCTAssertLessThan(MacOSMaintenanceMetrics.diagramBodyX + MacOSMaintenanceMetrics.diagramBodyWidth, 1)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.diagramMarkerSize, 0)
        XCTAssertGreaterThanOrEqual(MacOSMaintenanceMetrics.diagramMarkerTapSize, MacOSMaintenanceMetrics.diagramMarkerSize)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.diagramMarkerStep, 0)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.damageChipMinWidth, 0)
        XCTAssertGreaterThan(MacOSMaintenanceMetrics.areaFilterFadeWidth, 0)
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
}
#endif
