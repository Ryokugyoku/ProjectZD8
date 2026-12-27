#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// macOS 全体解析ハブおよびドライブトレインプロフィール編集シートの寸法定数整合を検証します。
final class MacOSAnalysisMetricsTests: XCTestCase {
    /// ドライブトレインプロフィール編集シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: Issue #97 で可変化したドライブトレインプロフィール編集シートの単調性を確認します。
    func testDrivetrainProfileSheetDimensionsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSAnalysisMetrics.drivetrainProfileSheetMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSAnalysisMetrics.drivetrainProfileSheetMinWidth,
            MacOSAnalysisMetrics.drivetrainProfileSheetIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSAnalysisMetrics.drivetrainProfileSheetIdealWidth,
            MacOSAnalysisMetrics.drivetrainProfileSheetMaxWidth
        )

        XCTAssertGreaterThan(MacOSAnalysisMetrics.drivetrainProfileSheetMinHeight, 0)
        XCTAssertLessThanOrEqual(
            MacOSAnalysisMetrics.drivetrainProfileSheetMinHeight,
            MacOSAnalysisMetrics.drivetrainProfileSheetIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSAnalysisMetrics.drivetrainProfileSheetIdealHeight,
            MacOSAnalysisMetrics.drivetrainProfileSheetMaxHeight
        )
    }

    /// 各設定編集シートの最小寸法が親ウインドウ最小寸法および Detail 利用可能幅内に収まることを検証します。
    ///
    /// 責務: ドライブトレインプロフィールおよび共通設定編集シートの最小寸法収容条件を確認します。
    func testSheetsMinimumSizeFitWithinAppShellMinimumWindow() {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth

        XCTAssertGreaterThan(MacOSAnalysisMetrics.sheetMinWidth, 0)
        XCTAssertGreaterThan(MacOSAnalysisMetrics.sheetMinHeight, 0)
        XCTAssertLessThanOrEqual(MacOSAnalysisMetrics.sheetMinWidth, availableDetailWidth)
        XCTAssertLessThanOrEqual(MacOSAnalysisMetrics.sheetMinHeight, 480)

        XCTAssertLessThanOrEqual(
            MacOSAnalysisMetrics.drivetrainProfileSheetMinWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSAnalysisMetrics.drivetrainProfileSheetMinWidth,
            availableDetailWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSAnalysisMetrics.drivetrainProfileSheetMinHeight,
            MacOSAppShellMetrics.minimumWindowHeight
        )
        XCTAssertLessThanOrEqual(MacOSAnalysisMetrics.drivetrainProfileSheetMinHeight, 480)
    }

    /// 解析ハブおよび詳細画面のレイアウト・グラフ寸法定数が妥当な不変条件を満たすことを検証します。
    ///
    /// 責務: 既存の公開レイアウト定数の正値性と大小関係を回帰検証します。
    func testLayoutAndChartMetricsMaintainInvariants() {
        XCTAssertGreaterThan(MacOSAnalysisMetrics.horizontalPadding, 0)
        XCTAssertGreaterThan(MacOSAnalysisMetrics.sectionSpacing, 0)
        XCTAssertGreaterThan(MacOSAnalysisMetrics.cardPadding, 0)
        XCTAssertGreaterThan(MacOSAnalysisMetrics.gridSpacing, 0)
        XCTAssertGreaterThan(MacOSAnalysisMetrics.groupedCornerRadius, 0)
        XCTAssertGreaterThanOrEqual(MacOSAnalysisMetrics.cardCornerRadius, MacOSAnalysisMetrics.groupedCornerRadius)

        XCTAssertGreaterThan(MacOSAnalysisMetrics.compactChartHeight, 0)
        XCTAssertLessThanOrEqual(MacOSAnalysisMetrics.compactChartHeight, MacOSAnalysisMetrics.chartHeight)
        XCTAssertGreaterThan(MacOSAnalysisMetrics.inspectorButtonSize, 0)
        XCTAssertGreaterThan(MacOSAnalysisMetrics.hubGaugeLineWidth, 0)
        XCTAssertLessThan(MacOSAnalysisMetrics.hubGaugeLineWidth, MacOSAnalysisMetrics.hubGaugeDiameter)

        XCTAssertGreaterThan(MacOSAnalysisMetrics.metricTileMinWidth, 0)
        XCTAssertLessThanOrEqual(MacOSAnalysisMetrics.metricTileMinWidth, MacOSAnalysisMetrics.bentoMinCardWidth)
        XCTAssertLessThan(MacOSAnalysisMetrics.bentoMinCardWidth, MacOSAnalysisMetrics.pageMaxWidth)
        XCTAssertGreaterThan(MacOSAnalysisMetrics.statusMinHeight, 0)
    }
}
#endif
