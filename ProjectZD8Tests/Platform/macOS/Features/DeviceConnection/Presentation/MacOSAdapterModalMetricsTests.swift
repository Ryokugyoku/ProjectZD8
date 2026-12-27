#if os(macOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// macOS のアダプター選択・接続情報確認モーダルシートの寸法定数と親ウインドウ最小寸法との整合を検証します。
final class MacOSAdapterModalMetricsTests: XCTestCase {
    /// アダプター選択シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能なアダプター選択シートの各軸寸法の単調性を確認します。
    func testSelectionSheetDimensionsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSAdapterModalMetrics.selectionMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.selectionMinWidth,
            MacOSAdapterModalMetrics.selectionIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.selectionIdealWidth,
            MacOSAdapterModalMetrics.selectionMaxWidth
        )
        XCTAssertTrue(MacOSAdapterModalMetrics.selectionMaxWidth.isFinite)
        XCTAssertLessThanOrEqual(MacOSAdapterModalMetrics.selectionMaxWidth, 1_200)

        XCTAssertGreaterThan(MacOSAdapterModalMetrics.selectionMinHeight, 0)
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.selectionMinHeight,
            MacOSAdapterModalMetrics.selectionIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.selectionIdealHeight,
            MacOSAdapterModalMetrics.selectionMaxHeight
        )
        XCTAssertTrue(MacOSAdapterModalMetrics.selectionMaxHeight.isFinite)
        XCTAssertLessThanOrEqual(MacOSAdapterModalMetrics.selectionMaxHeight, 1_200)
    }

    /// 接続情報詳細シートの幅・高さ定数が正かつ min <= ideal <= max を満たすことを検証します。
    ///
    /// 責務: リサイズ可能な接続情報詳細シートの各軸寸法の単調性を確認します。
    func testDetailSheetDimensionsAreMonotonicAndPositive() {
        XCTAssertGreaterThan(MacOSAdapterModalMetrics.detailMinWidth, 0)
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailMinWidth,
            MacOSAdapterModalMetrics.detailIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailIdealWidth,
            MacOSAdapterModalMetrics.detailMaxWidth
        )
        XCTAssertTrue(MacOSAdapterModalMetrics.detailMaxWidth.isFinite)
        XCTAssertLessThanOrEqual(MacOSAdapterModalMetrics.detailMaxWidth, 1_200)

        XCTAssertGreaterThan(MacOSAdapterModalMetrics.detailMinHeight, 0)
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailMinHeight,
            MacOSAdapterModalMetrics.detailIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailIdealHeight,
            MacOSAdapterModalMetrics.detailMaxHeight
        )
        XCTAssertTrue(MacOSAdapterModalMetrics.detailMaxHeight.isFinite)
        XCTAssertLessThanOrEqual(MacOSAdapterModalMetrics.detailMaxHeight, 1_200)
    }

    /// 両シートの最小寸法が親ウインドウ最小寸法・Detail 利用可能幅・Issue #97 最小高さ制約内に収まることを検証します。
    ///
    /// 責務: 選択シートおよび詳細シートが最小ウインドウ `1020x540` と `<= 480pt` 高さ制約に適合することを確認します。
    func testMinimumDimensionsFitWithinAppShellMinimumWindow() {
        let availableDetailWidth =
            MacOSAppShellMetrics.minimumWindowWidth - MacOSAppShellMetrics.appSidebarMaxWidth

        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.selectionMinWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
        XCTAssertLessThanOrEqual(MacOSAdapterModalMetrics.selectionMinWidth, availableDetailWidth)
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.selectionMinHeight,
            MacOSAppShellMetrics.minimumWindowHeight
        )
        XCTAssertLessThanOrEqual(MacOSAdapterModalMetrics.selectionMinHeight, 480)

        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailMinWidth,
            MacOSAppShellMetrics.minimumWindowWidth
        )
        XCTAssertLessThanOrEqual(MacOSAdapterModalMetrics.detailMinWidth, availableDetailWidth)
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailMinHeight,
            MacOSAppShellMetrics.minimumWindowHeight
        )
        XCTAssertLessThanOrEqual(MacOSAdapterModalMetrics.detailMinHeight, 480)
    }

    /// 選択シートが親シートとして詳細シート以上の最小・標準・最大寸法を保つことを検証します。
    ///
    /// 責務: 子シートとなる詳細シートが選択シートに対して過剰に大きくならない階層関係を確認します。
    func testSelectionSheetDimensionsAreAtLeastDetailSheetDimensions() {
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailMinWidth,
            MacOSAdapterModalMetrics.selectionMinWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailIdealWidth,
            MacOSAdapterModalMetrics.selectionIdealWidth
        )
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailMaxWidth,
            MacOSAdapterModalMetrics.selectionMaxWidth
        )

        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailMinHeight,
            MacOSAdapterModalMetrics.selectionMinHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailIdealHeight,
            MacOSAdapterModalMetrics.selectionIdealHeight
        )
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.detailMaxHeight,
            MacOSAdapterModalMetrics.selectionMaxHeight
        )
    }

    /// アイコン枠および詳細項目ラベル列幅が正かつシート最小寸法に無理なく収まることを検証します。
    ///
    /// 責務: ヘッダーアイコン・候補行アイコン・詳細ラベル列幅の妥当性を確認します。
    func testAccessoryLayoutMetricsFitWithinMinimumSheetDimensions() {
        XCTAssertGreaterThan(MacOSAdapterModalMetrics.headerIconSize, 0)
        XCTAssertLessThan(MacOSAdapterModalMetrics.headerIconSize, MacOSAdapterModalMetrics.detailMinWidth)
        XCTAssertLessThan(MacOSAdapterModalMetrics.headerIconSize, MacOSAdapterModalMetrics.detailMinHeight)

        XCTAssertGreaterThan(MacOSAdapterModalMetrics.candidateIconSize, 0)
        XCTAssertLessThanOrEqual(
            MacOSAdapterModalMetrics.candidateIconSize,
            MacOSAdapterModalMetrics.headerIconSize
        )
        XCTAssertLessThan(MacOSAdapterModalMetrics.candidateIconSize, MacOSAdapterModalMetrics.selectionMinWidth)

        XCTAssertGreaterThan(MacOSAdapterModalMetrics.detailLabelWidth, 0)
        XCTAssertLessThan(MacOSAdapterModalMetrics.detailLabelWidth, MacOSAdapterModalMetrics.detailMinWidth / 2)

        let horizontalChromeAndSpacing = DesignSpacingTokens.lg * 3
        let minimumValueColumnWidth =
            MacOSAdapterModalMetrics.detailMinWidth - MacOSAdapterModalMetrics.detailLabelWidth - horizontalChromeAndSpacing
        XCTAssertGreaterThanOrEqual(minimumValueColumnWidth, 200)
    }
}
#endif
