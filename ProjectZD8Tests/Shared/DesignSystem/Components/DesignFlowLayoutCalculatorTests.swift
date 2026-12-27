import CoreGraphics
import XCTest
@testable import ProjectZD8

/// `DesignFlowLayoutCalculator` の初期化正規化・折り返し計算・垂直揃え・境界値・異常入力を検証します。
final class DesignFlowLayoutCalculatorTests: XCTestCase {
    /// 既定初期化および負値・非有限値スペースの 0 クランプを検証します。
    ///
    /// 責務: 既定値が 0 / `.center` となり、負数・`NaN`・正負の無限大が 0 へ正規化されることを確認します。
    func testInitializerDefaultsAndSanitizesInvalidSpacing() {
        let defaults = DesignFlowLayoutCalculator()
        XCTAssertEqual(defaults.horizontalSpacing, 0)
        XCTAssertEqual(defaults.verticalSpacing, 0)
        XCTAssertEqual(defaults.lineAlignment, .center)

        let sanitized = DesignFlowLayoutCalculator(
            horizontalSpacing: -8,
            verticalSpacing: .nan,
            lineAlignment: .top
        )
        XCTAssertEqual(sanitized.horizontalSpacing, 0)
        XCTAssertEqual(sanitized.verticalSpacing, 0)
        XCTAssertEqual(sanitized.lineAlignment, .top)

        let infinite = DesignFlowLayoutCalculator(
            horizontalSpacing: .infinity,
            verticalSpacing: -.infinity,
            lineAlignment: .bottom
        )
        XCTAssertEqual(infinite.horizontalSpacing, 0)
        XCTAssertEqual(infinite.verticalSpacing, 0)
        XCTAssertEqual(infinite.lineAlignment, .bottom)
    }

    /// 空配列入力時に `.empty` が返却されることを検証します。
    ///
    /// 責務: 要素 0 件の場合に `totalSize == .zero` かつ `frames` が空配列になることを確認します。
    func testArrangeEmptySizesReturnsEmptyArrangement() {
        let calculator = DesignFlowLayoutCalculator(horizontalSpacing: 8, verticalSpacing: 6)

        let result = calculator.arrange(sizes: [], maxWidth: 120)

        XCTAssertEqual(result, .empty)
        XCTAssertEqual(result.totalSize, .zero)
        XCTAssertTrue(result.frames.isEmpty)
    }

    /// `maxWidth` が `nil` または正の無限大のとき全要素が 1 行に配置されることを検証します。
    ///
    /// 責務: 幅無制限指定時に折り返しが発生せず、水平間隔を加算した 1 行の矩形と外接サイズが算出されることを確認します。
    func testArrangeUnlimitedMaxWidthPlacesAllItemsInSingleRow() {
        let calculator = DesignFlowLayoutCalculator(
            horizontalSpacing: 8,
            verticalSpacing: 12,
            lineAlignment: .top
        )
        let sizes = [
            CGSize(width: 40, height: 20),
            CGSize(width: 50, height: 30),
            CGSize(width: 30, height: 10)
        ]

        let nilWidthResult = calculator.arrange(sizes: sizes, maxWidth: nil)
        let infiniteWidthResult = calculator.arrange(sizes: sizes, maxWidth: .infinity)

        let expected = DesignFlowLayoutCalculator.Arrangement(
            totalSize: CGSize(width: 136, height: 30),
            frames: [
                CGRect(x: 0, y: 0, width: 40, height: 20),
                CGRect(x: 48, y: 0, width: 50, height: 30),
                CGRect(x: 106, y: 0, width: 30, height: 10)
            ]
        )
        XCTAssertEqual(nilWidthResult, expected)
        XCTAssertEqual(infiniteWidthResult, expected)
    }

    /// 有限の `maxWidth` 境界（ちょうど収まる場合と 1pt 超過する場合）での折り返し挙動を検証します。
    ///
    /// 責務: 累積幅＋水平間隔＋要素幅が `maxWidth` 以下の場合は同行、超過時は次行へ折り返されることを確認します。
    func testArrangeWrapsAtExactMaxWidthBoundary() {
        let calculator = DesignFlowLayoutCalculator(
            horizontalSpacing: 10,
            verticalSpacing: 6,
            lineAlignment: .top
        )
        let sizes = [
            CGSize(width: 40, height: 20),
            CGSize(width: 50, height: 20),
            CGSize(width: 30, height: 24)
        ]

        // 40 + 10 + 50 = 100 で 2 要素目がちょうど収まり、3 要素目で折り返す
        let exactFit = calculator.arrange(sizes: sizes, maxWidth: 100)
        XCTAssertEqual(exactFit.totalSize, CGSize(width: 100, height: 50))
        XCTAssertEqual(
            exactFit.frames,
            [
                CGRect(x: 0, y: 0, width: 40, height: 20),
                CGRect(x: 50, y: 0, width: 50, height: 20),
                CGRect(x: 0, y: 26, width: 30, height: 24)
            ]
        )

        // maxWidth = 99 では 2 要素目で折り返し、2 行目に 2・3 要素目（幅 50 + 10 + 30 = 90）が収まる
        let overflowByOne = calculator.arrange(sizes: sizes, maxWidth: 99)
        XCTAssertEqual(overflowByOne.totalSize, CGSize(width: 90, height: 50))
        XCTAssertEqual(
            overflowByOne.frames,
            [
                CGRect(x: 0, y: 0, width: 40, height: 20),
                CGRect(x: 0, y: 26, width: 50, height: 20),
                CGRect(x: 60, y: 26, width: 30, height: 24)
            ]
        )
    }

    /// 0 以下・`NaN`・負の無限大の `maxWidth` で各要素が 1 行 1 要素ずつ配置されることを検証します。
    ///
    /// 責務: `maxWidth <= 0` 相当の境界・異常値でも行の先頭要素は配置され、2 要素目以降は必ず改行されることを確認します。
    func testArrangeZeroNegativeAndInvalidMaxWidthPlacesOneItemPerRow() {
        let calculator = DesignFlowLayoutCalculator(
            horizontalSpacing: 10,
            verticalSpacing: 4,
            lineAlignment: .top
        )
        let sizes = [
            CGSize(width: 60, height: 15),
            CGSize(width: 25, height: 20)
        ]
        let expected = DesignFlowLayoutCalculator.Arrangement(
            totalSize: CGSize(width: 60, height: 39),
            frames: [
                CGRect(x: 0, y: 0, width: 60, height: 15),
                CGRect(x: 0, y: 19, width: 25, height: 20)
            ]
        )

        for invalidMaxWidth in [CGFloat.zero, -20, .nan, -.infinity] {
            XCTAssertEqual(calculator.arrange(sizes: sizes, maxWidth: invalidMaxWidth), expected)
        }
    }

    /// `maxWidth == 0` のときに幅 0 の要素が連続しても、水平スペースの有無に関わらず 1 行 1 要素へ折り返されることを検証します。
    ///
    /// 責務: `guard maxWidth > 0 else { return false }` に対する変異（`>= 0` 化や条件削除）でも `horizontalSpacing == 0` の幅 0 連続要素が同行へ結合されないことを確認します。
    func testArrangeZeroMaxWidthWrapsConsecutiveZeroWidthItemsRegardlessOfHorizontalSpacing() {
        let sizes = [
            CGSize(width: 0, height: 10),
            CGSize(width: 0, height: 12),
            CGSize(width: 0, height: 8)
        ]
        let expected = DesignFlowLayoutCalculator.Arrangement(
            totalSize: CGSize(width: 0, height: 38),
            frames: [
                CGRect(x: 0, y: 0, width: 0, height: 10),
                CGRect(x: 0, y: 14, width: 0, height: 12),
                CGRect(x: 0, y: 30, width: 0, height: 8)
            ]
        )

        let zeroHorizontalSpacing = DesignFlowLayoutCalculator(
            horizontalSpacing: 0,
            verticalSpacing: 4,
            lineAlignment: .top
        )
        XCTAssertEqual(zeroHorizontalSpacing.arrange(sizes: sizes, maxWidth: 0), expected)

        let positiveHorizontalSpacing = DesignFlowLayoutCalculator(
            horizontalSpacing: 8,
            verticalSpacing: 4,
            lineAlignment: .top
        )
        XCTAssertEqual(positiveHorizontalSpacing.arrange(sizes: sizes, maxWidth: 0), expected)
    }

    /// 最大幅を超える単一要素も行頭に単独配置され、後続要素と適切に折り返されることを検証します。
    ///
    /// 責務: 1 要素の幅が `maxWidth` より大きくても先頭要素が欠落せず配置され、全体幅がその要素幅へ広がることを確認します。
    func testArrangeOversizedSingleItemRemainsOnOwnRow() {
        let calculator = DesignFlowLayoutCalculator(
            horizontalSpacing: 8,
            verticalSpacing: 5,
            lineAlignment: .top
        )
        let sizes = [
            CGSize(width: 30, height: 16),
            CGSize(width: 150, height: 20),
            CGSize(width: 40, height: 16)
        ]

        let result = calculator.arrange(sizes: sizes, maxWidth: 100)

        XCTAssertEqual(result.totalSize, CGSize(width: 150, height: 62))
        XCTAssertEqual(
            result.frames,
            [
                CGRect(x: 0, y: 0, width: 30, height: 16),
                CGRect(x: 0, y: 21, width: 150, height: 20),
                CGRect(x: 0, y: 46, width: 40, height: 16)
            ]
        )
    }

    /// 行内垂直揃え（`.top` / `.center` / `.bottom`）の Y オフセット計算を検証します。
    ///
    /// 責務: 高さの異なる要素が同一行にあるとき、各 `LineAlignment` に応じた Y 座標になることを確認します。
    func testArrangeAppliesLineAlignmentOffsetsAcrossMultiRowLayout() {
        let sizes = [
            CGSize(width: 40, height: 10),
            CGSize(width: 40, height: 30),
            CGSize(width: 30, height: 12),
            CGSize(width: 30, height: 20)
        ]

        let topResult = DesignFlowLayoutCalculator(
            horizontalSpacing: 8,
            verticalSpacing: 10,
            lineAlignment: .top
        ).arrange(sizes: sizes, maxWidth: 100)
        XCTAssertEqual(
            topResult.frames,
            [
                CGRect(x: 0, y: 0, width: 40, height: 10),
                CGRect(x: 48, y: 0, width: 40, height: 30),
                CGRect(x: 0, y: 40, width: 30, height: 12),
                CGRect(x: 38, y: 40, width: 30, height: 20)
            ]
        )

        let centerResult = DesignFlowLayoutCalculator(
            horizontalSpacing: 8,
            verticalSpacing: 10,
            lineAlignment: .center
        ).arrange(sizes: sizes, maxWidth: 100)
        XCTAssertEqual(
            centerResult.frames,
            [
                CGRect(x: 0, y: 10, width: 40, height: 10),
                CGRect(x: 48, y: 0, width: 40, height: 30),
                CGRect(x: 0, y: 44, width: 30, height: 12),
                CGRect(x: 38, y: 40, width: 30, height: 20)
            ]
        )

        let bottomResult = DesignFlowLayoutCalculator(
            horizontalSpacing: 8,
            verticalSpacing: 10,
            lineAlignment: .bottom
        ).arrange(sizes: sizes, maxWidth: 100)
        XCTAssertEqual(
            bottomResult.frames,
            [
                CGRect(x: 0, y: 20, width: 40, height: 10),
                CGRect(x: 48, y: 0, width: 40, height: 30),
                CGRect(x: 0, y: 48, width: 30, height: 12),
                CGRect(x: 38, y: 40, width: 30, height: 20)
            ]
        )
    }

    /// 負値・非有限値を含む要素サイズが 0 以上へ正規化されて配置されることを検証します。
    ///
    /// 責務: 異常サイズ（負数・`NaN`・正負の無限大）が 0 として扱われ、`NaN` 座標が伝播しないことを確認します。
    func testArrangeSanitizesNegativeAndNonFiniteItemSizes() {
        let calculator = DesignFlowLayoutCalculator(
            horizontalSpacing: 6,
            verticalSpacing: 4,
            lineAlignment: .center
        )
        let sizes = [
            CGSize(width: CGFloat(-12), height: CGFloat.nan),
            CGSize(width: CGFloat.infinity, height: -CGFloat.infinity),
            CGSize(width: 24, height: 10)
        ]

        let result = calculator.arrange(sizes: sizes, maxWidth: 100)

        XCTAssertEqual(result.totalSize, CGSize(width: 36, height: 10))
        XCTAssertEqual(
            result.frames,
            [
                CGRect(x: 0, y: 5, width: 0, height: 0),
                CGRect(x: 6, y: 5, width: 0, height: 0),
                CGRect(x: 12, y: 0, width: 24, height: 10)
            ]
        )
    }

    /// 計算器および配置結果の `Equatable` 比較が正しく動作することを検証します。
    ///
    /// 責務: 正規化後に同一設定となる計算器同士が等価であり、差異があれば非等価と判定されることを確認します。
    func testEquatableConformanceForCalculatorAndArrangement() {
        let base = DesignFlowLayoutCalculator(horizontalSpacing: 6, verticalSpacing: 4, lineAlignment: .center)
        let same = DesignFlowLayoutCalculator(horizontalSpacing: 6, verticalSpacing: 4, lineAlignment: .center)
        let different = DesignFlowLayoutCalculator(horizontalSpacing: 8, verticalSpacing: 4, lineAlignment: .top)

        XCTAssertEqual(base, same)
        XCTAssertNotEqual(base, different)

        let zeroSanitized = DesignFlowLayoutCalculator(horizontalSpacing: -1, verticalSpacing: .nan)
        XCTAssertEqual(zeroSanitized, DesignFlowLayoutCalculator())
    }
}
