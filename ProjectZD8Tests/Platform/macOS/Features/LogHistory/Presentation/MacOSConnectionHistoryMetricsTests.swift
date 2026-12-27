#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// macOS 接続履歴画面の 2 ペイン幅定数と AppShell 最小幅との整合を検証します。
final class MacOSConnectionHistoryMetricsTests: XCTestCase {
    /// 左一覧ペインと右詳細ペインの幅定数が正かつ単調増加であることを検証します。
    ///
    /// 責務: min <= ideal <= max の単調性と詳細領域の最小・最大幅順序を確認します。
    func testSidebarAndDetailWidthsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.sidebarMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSConnectionHistoryMetrics.sidebarMinWidth,
            MacOSConnectionHistoryMetrics.sidebarIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSConnectionHistoryMetrics.sidebarIdealWidth,
            MacOSConnectionHistoryMetrics.sidebarMaxWidth
        )
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.detailMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSConnectionHistoryMetrics.detailMinWidth,
            MacOSConnectionHistoryMetrics.detailMaxWidth
        )
    }

    /// 最小ウインドウ幅かつ AppShell サイドバー最大展開時に 2 ペイン最小幅合計が収まることを検証します。
    ///
    /// 責務: Issue #77 の右端見切れ防止条件（区切り線 2pt 想定含む）を満たすことを確認します。
    func testMinimumWindowWithMaxAppSidebarFitsTwoPaneMinimumWidths() {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth
        let requiredTwoPaneWidth =
            MacOSConnectionHistoryMetrics.sidebarMinWidth + MacOSConnectionHistoryMetrics.detailMinWidth
        let splitDividerAllowance: CGFloat = 2

        XCTAssertGreaterThanOrEqual(
            availableDetailWidth,
            requiredTwoPaneWidth + splitDividerAllowance
        )
    }

    /// 補助アイコンやルートカード列幅が最小詳細幅に対して破綻しないことを検証します。
    ///
    /// 責務: 内部補助定数が正であり、右詳細ペイン最小幅内にルート補助列が収まることを確認します。
    func testRouteAndControlMetricsAreConsistent() {
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.rowIconSize, 0)
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.heroIconSize, 0)
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.trainingIconSize, 0)
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.filterPickerMinWidth, 0)
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.uploadProgressWidth, 0)
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.warningIconSize, 0)
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.routeMapHeight, 0)
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.routeStatusMinHeight, 0)
        XCTAssertGreaterThan(MacOSConnectionHistoryMetrics.routeSideColumnWidth, 0)
        XCTAssertLessThan(
            MacOSConnectionHistoryMetrics.routeSideColumnWidth,
            MacOSConnectionHistoryMetrics.detailMinWidth
        )
    }
}
#endif
