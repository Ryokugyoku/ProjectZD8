import SwiftUI
import XCTest
@testable import ProjectZD8

/// `DesignRadiusTokens` の角丸半径定数と連続角丸シェイプ生成を検証します。
@MainActor
final class DesignRadiusTokensTests: XCTestCase {
    /// 全角丸トークンが規定の数値および連続角丸スタイルを持つことを検証します。
    ///
    /// 責務: `sm`〜`capsule` の定数値・順序・`cornerStyle == .continuous` を確認します。
    func testRadiusTokensMatchDesignSpecification() {
        XCTAssertEqual(DesignRadiusTokens.sm, 4)
        XCTAssertEqual(DesignRadiusTokens.standard, 8)
        XCTAssertEqual(DesignRadiusTokens.button, 10)
        XCTAssertEqual(DesignRadiusTokens.md, 12)
        XCTAssertEqual(DesignRadiusTokens.lg, 16)
        XCTAssertEqual(DesignRadiusTokens.glassPill, 22)
        XCTAssertEqual(DesignRadiusTokens.xl, 24)
        XCTAssertEqual(DesignRadiusTokens.capsule, 9999)
        XCTAssertEqual(DesignRadiusTokens.cornerStyle, .continuous)

        let ordered = [
            DesignRadiusTokens.sm,
            DesignRadiusTokens.standard,
            DesignRadiusTokens.button,
            DesignRadiusTokens.md,
            DesignRadiusTokens.lg,
            DesignRadiusTokens.glassPill,
            DesignRadiusTokens.xl,
            DesignRadiusTokens.capsule
        ]
        XCTAssertEqual(ordered, ordered.sorted())
        XCTAssertEqual(Set(ordered).count, ordered.count)
    }

    /// `shape(_:)` が指定半径と連続角丸スタイルを持つ `RoundedRectangle` を生成することを検証します。
    ///
    /// 責務: 任意の角丸半径を渡したときに `cornerSize`・`style`・描画パスが正しく構成されることを確認します。
    func testShapeBuildsContinuousRoundedRectangleWithExpectedRadius() {
        let radii = [
            DesignRadiusTokens.sm,
            DesignRadiusTokens.standard,
            DesignRadiusTokens.md,
            DesignRadiusTokens.glassPill
        ]
        let bounds = CGRect(x: 0, y: 0, width: 120, height: 48)

        for radius in radii {
            let rectangle = DesignRadiusTokens.shape(radius)
            XCTAssertEqual(rectangle.cornerSize, CGSize(width: radius, height: radius))
            XCTAssertEqual(rectangle.style, .continuous)
            XCTAssertFalse(rectangle.path(in: bounds).isEmpty)
        }
    }
}
