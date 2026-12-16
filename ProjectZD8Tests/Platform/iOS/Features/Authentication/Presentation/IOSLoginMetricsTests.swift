#if os(iOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// iOSログイン画面のレスポンシブ寸法規則を検証します。
final class IOSLoginMetricsTests: XCTestCase {
    /// 小さいiPhone幅でもコンテンツと余白が表示領域内に収まることを検証します。
    ///
    /// 責務: 狭いiPhone表示領域が最小操作幅を保つ寸法へ解決されることを確認します。
    func testNarrowPhoneMetricsRemainWithinAvailableWidth() {
        let metrics = IOSLoginMetrics.resolve(
            size: CGSize(width: 320, height: 568),
            usesAccessibilityText: false
        )

        XCTAssertLessThanOrEqual(
            metrics.contentMaxWidth + (metrics.horizontalPadding * 2),
            320
        )
        XCTAssertTrue(metrics.usesCompactHeight)
        XCTAssertGreaterThanOrEqual(metrics.horizontalPadding, 18)
    }

    /// iPhone縦向きで一列構成かつ認証パネルを下部固定にすることを検証します。
    ///
    /// 責務: 一般的なiPhone表示領域でログイン操作が常に届く構成になることを確認します。
    func testPortraitPhoneDocksAuthenticationPanel() {
        let metrics = IOSLoginMetrics.resolve(
            size: CGSize(width: 393, height: 759),
            usesAccessibilityText: false
        )

        XCTAssertEqual(metrics.layout, .singleColumn)
        XCTAssertTrue(metrics.docksAuthenticationPanel)
        XCTAssertEqual(metrics.capabilityColumnCount, 3)
    }

    /// iPhone横向きが二列構成になり、両列が表示幅に収まることを検証します。
    ///
    /// 責務: 高さの少ない横長表示を左右分割構成へ変換することを確認します。
    func testLandscapePhoneUsesSplitLayoutWithinWidth() {
        let size = CGSize(width: 734, height: 372)
        let metrics = IOSLoginMetrics.resolve(size: size, usesAccessibilityText: false)

        XCTAssertEqual(metrics.layout, .split)
        XCTAssertFalse(metrics.docksAuthenticationPanel)
        XCTAssertLessThanOrEqual(
            (metrics.horizontalPadding * 2) + metrics.contentMaxWidth + metrics.columnSpacing + metrics.panelWidth,
            size.width
        )
        XCTAssertLessThanOrEqual(metrics.heroDiameter, size.height * 0.4)
    }

    /// iPad縦向きが中央一列構成で、意匠が上限寸法に収まることを検証します。
    ///
    /// 責務: 縦長の大画面を読みやすい幅の一列構成へ変換することを確認します。
    func testPortraitPadUsesCenteredSingleColumn() {
        let metrics = IOSLoginMetrics.resolve(
            size: CGSize(width: 820, height: 1140),
            usesAccessibilityText: false
        )

        XCTAssertEqual(metrics.layout, .singleColumn)
        XCTAssertFalse(metrics.docksAuthenticationPanel)
        XCTAssertLessThanOrEqual(metrics.contentMaxWidth, 560)
        XCTAssertLessThanOrEqual(metrics.heroDiameter, 280)
    }

    /// iPad横向きが二列構成で大型見出しを使うことを検証します。
    ///
    /// 責務: 広い横長表示をショーケースと認証パネルの二列へ変換することを確認します。
    func testLandscapePadUsesSplitLayoutWithDisplayTitle() {
        let metrics = IOSLoginMetrics.resolve(
            size: CGSize(width: 1180, height: 800),
            usesAccessibilityText: false
        )

        XCTAssertEqual(metrics.layout, .split)
        XCTAssertTrue(metrics.usesDisplayTitle)
        XCTAssertLessThanOrEqual(metrics.panelWidth, 440)
    }

    /// アクセシビリティ文字サイズがコンパクト高さ構成を要求することを検証します。
    ///
    /// 責務: 文字拡大状態をスクロール前提のiOSコンパクト構成へ変換します。
    func testAccessibilityTextUsesCompactLayout() {
        let metrics = IOSLoginMetrics.resolve(
            size: CGSize(width: 430, height: 932),
            usesAccessibilityText: true
        )

        XCTAssertTrue(metrics.usesCompactHeight)
        XCTAssertEqual(metrics.layout, .singleColumn)
        XCTAssertFalse(metrics.docksAuthenticationPanel)
        XCTAssertEqual(metrics.capabilityColumnCount, 1)
    }

    /// 水平余白の幅・高さ境界（359/360、699/700、499/500）が仕様どおり解決されることを検証します。
    ///
    /// 責務: 狭い端末・標準端末・大画面端末の左右余白が境界値で正確に切り替わることを確認します。
    func testHorizontalPaddingBoundaries() {
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 359, height: 700), usesAccessibilityText: false).horizontalPadding,
            18
        )
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 360, height: 700), usesAccessibilityText: false).horizontalPadding,
            24
        )
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 699, height: 500), usesAccessibilityText: false).horizontalPadding,
            24
        )
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 700, height: 499), usesAccessibilityText: false).horizontalPadding,
            24
        )
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 700, height: 500), usesAccessibilityText: false).horizontalPadding,
            40
        )
    }

    /// 二列構成の採用判定が幅560pt境界と縦横比（width >= height * 0.9）に従うことを検証します。
    ///
    /// 責務: 幅不足や縦長比率のときに一列へフォールバックし、境界上で二列へ切り替わることを確認します。
    func testSplitLayoutWidthAndAspectBoundaries() {
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 559, height: 400), usesAccessibilityText: false).layout,
            .singleColumn
        )
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 560, height: 400), usesAccessibilityText: false).layout,
            .split
        )
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 560, height: 622), usesAccessibilityText: false).layout,
            .split
        )
        XCTAssertEqual(
            IOSLoginMetrics.resolve(size: CGSize(width: 560, height: 623), usesAccessibilityText: false).layout,
            .singleColumn
        )
    }

    /// 拡大文字利用時は幅900pt未満で一列、900pt以上で二列かつ1列特性表示になることを検証します。
    ///
    /// 責務: アクセシビリティ文字サイズの899/900pt境界が正しく適用されることを確認します。
    func testSplitLayoutAccessibilityWidthThreshold() {
        let narrowA11y = IOSLoginMetrics.resolve(
            size: CGSize(width: 899, height: 600),
            usesAccessibilityText: true
        )
        XCTAssertEqual(narrowA11y.layout, .singleColumn)
        XCTAssertEqual(narrowA11y.capabilityColumnCount, 1)
        XCTAssertTrue(narrowA11y.usesCompactHeight)

        let wideA11y = IOSLoginMetrics.resolve(
            size: CGSize(width: 900, height: 600),
            usesAccessibilityText: true
        )
        XCTAssertEqual(wideA11y.layout, .split)
        XCTAssertEqual(wideA11y.capabilityColumnCount, 1)
        XCTAssertFalse(wideA11y.usesDisplayTitle)
        XCTAssertTrue(wideA11y.usesCompactHeight)
    }

    /// 二列構成時の列間隔・大型タイトル・コンパクト高さの境界（幅999/1000、高さ699/700）を検証します。
    ///
    /// 責務: `makeSplitMetrics` 内の全閾値が期待通りの寸法値を返すことを確認します。
    func testSplitMetricsColumnSpacingTitleAndHeightBoundaries() {
        let width999 = IOSLoginMetrics.resolve(
            size: CGSize(width: 999, height: 699),
            usesAccessibilityText: false
        )
        XCTAssertEqual(width999.layout, .split)
        XCTAssertEqual(width999.columnSpacing, 28)
        XCTAssertFalse(width999.usesDisplayTitle)
        XCTAssertTrue(width999.usesCompactHeight)
        XCTAssertEqual(width999.sectionSpacing, 16)

        let width1000 = IOSLoginMetrics.resolve(
            size: CGSize(width: 1000, height: 700),
            usesAccessibilityText: false
        )
        XCTAssertEqual(width1000.layout, .split)
        XCTAssertEqual(width1000.columnSpacing, 64)
        XCTAssertTrue(width1000.usesDisplayTitle)
        XCTAssertFalse(width1000.usesCompactHeight)
        XCTAssertEqual(width1000.sectionSpacing, 26)
        XCTAssertEqual(width1000.capabilityColumnCount, 3)
    }

    /// 一列構成時の下部固定（幅599/600）および高さ境界（699/700）を検証します。
    ///
    /// 責務: `makeSingleColumnMetrics` のドッキング条件とセクション間隔が境界値で切り替わることを確認します。
    func testSingleColumnDockingAndHeightBoundaries() {
        let docked = IOSLoginMetrics.resolve(
            size: CGSize(width: 599, height: 699),
            usesAccessibilityText: false
        )
        XCTAssertEqual(docked.layout, .singleColumn)
        XCTAssertTrue(docked.docksAuthenticationPanel)
        XCTAssertTrue(docked.usesCompactHeight)
        XCTAssertEqual(docked.sectionSpacing, 18)

        let undocked = IOSLoginMetrics.resolve(
            size: CGSize(width: 600, height: 700),
            usesAccessibilityText: false
        )
        XCTAssertEqual(undocked.layout, .singleColumn)
        XCTAssertFalse(undocked.docksAuthenticationPanel)
        XCTAssertFalse(undocked.usesCompactHeight)
        XCTAssertEqual(undocked.sectionSpacing, 26)
        XCTAssertFalse(undocked.usesDisplayTitle)
    }
}
#endif
