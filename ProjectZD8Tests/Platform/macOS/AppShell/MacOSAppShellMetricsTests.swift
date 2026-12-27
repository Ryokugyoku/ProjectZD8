#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// macOS AppShellのサイドバー高さ追従規則とウインドウ最小寸法整合を検証します。
final class MacOSAppShellMetricsTests: XCTestCase {
    /// ウインドウ最小寸法とサイドバー幅定数が整合していることを検証します。
    ///
    /// 責務: Issue #77 の最小ウインドウ幅とサイドバー最大幅が正の利用可能詳細幅を確保することを確認します。
    func testWindowMinimumDimensionsArePositiveAndConsistent() {
        XCTAssertEqual(MacOSAppShellMetrics.minimumWindowWidth, 1_020, accuracy: 0.001)
        XCTAssertEqual(MacOSAppShellMetrics.minimumWindowHeight, 540, accuracy: 0.001)
        XCTAssertGreaterThan(MacOSAppShellMetrics.appSidebarMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSAppShellMetrics.appSidebarMinWidth,
            MacOSAppShellMetrics.appSidebarIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSAppShellMetrics.appSidebarIdealWidth,
            MacOSAppShellMetrics.appSidebarMaxWidth
        )
        XCTAssertLessThan(
            MacOSAppShellMetrics.appSidebarMaxWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
    }

    /// 640×420で5件のナビゲーションを優先するコンパクト寸法になることを検証します。
    ///
    /// 責務: 最小ウインドウを補助情報省略済みのサイドバー寸法へ変換することを確認します。
    func testMinimumWindowUsesCompactSidebarHeight() {
        let metrics = MacOSAppShellMetrics.resolve(for: CGSize(width: 640, height: 420))

        XCTAssertTrue(metrics.usesCompactSidebarHeight)
        XCTAssertLessThan(metrics.rowHeight, 40)
    }

    /// 1,200×800で補助文とフッターを保持する通常寸法になることを検証します。
    ///
    /// 責務: 参照ウインドウが情報量を省略しないサイドバー寸法になることを確認します。
    func testReferenceWindowKeepsExpandedSidebar() {
        let metrics = MacOSAppShellMetrics.resolve(for: CGSize(width: 1_200, height: 800))

        XCTAssertFalse(metrics.usesCompactSidebarHeight)
        XCTAssertEqual(metrics.rowHeight, 62, accuracy: 0.001)
    }

    /// 極小および巨大ウインドウで倍率が上下限にクランプされることを検証します。
    ///
    /// 責務: 表示倍率が 0.82〜1.35 の許容範囲内に制限されることを確認します。
    func testResolveClampsScaleAtLowerAndUpperBounds() {
        let tiny = MacOSAppShellMetrics.resolve(for: CGSize(width: 300, height: 200))
        let huge = MacOSAppShellMetrics.resolve(for: CGSize(width: 2_400, height: 1_600))

        XCTAssertEqual(tiny.scale, 0.82, accuracy: 0.001)
        XCTAssertEqual(huge.scale, 1.35, accuracy: 0.001)
        XCTAssertEqual(huge.sidebarWidth, 272 * 1.35, accuracy: 0.001)
    }

    /// 高さの閾値 560pt 境界でコンパクトサイドバー切替が正しく判定されることを検証します。
    ///
    /// 責務: 559.9pt 未満側でコンパクト、560pt 以上で通常表示に切り替わることを確認します。
    func testResolveCompactSidebarHeightThreshold() {
        let justBelow = MacOSAppShellMetrics.resolve(for: CGSize(width: 1_020, height: 559.9))
        let atThreshold = MacOSAppShellMetrics.resolve(for: CGSize(width: 1_020, height: 560))

        XCTAssertTrue(justBelow.usesCompactSidebarHeight)
        XCTAssertFalse(atThreshold.usesCompactSidebarHeight)
    }
}
#endif
