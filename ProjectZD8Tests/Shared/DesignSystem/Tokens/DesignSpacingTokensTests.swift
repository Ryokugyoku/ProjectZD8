import CoreGraphics
import XCTest
@testable import ProjectZD8

/// `DesignSpacingTokens` の余白・間隔トークン値を検証します。
@MainActor
final class DesignSpacingTokensTests: XCTestCase {
    /// すべての余白トークンが規定の数値と 4pt グリッド基準を満たすことを検証します。
    ///
    /// 責務: `xs`〜`xl`・`gutter`・`margin` の数値定義と段階的順序関係を確認します。
    func testSpacingTokensMatchDesignSpecification() {
        XCTAssertEqual(DesignSpacingTokens.xs, 4)
        XCTAssertEqual(DesignSpacingTokens.sm, 8)
        XCTAssertEqual(DesignSpacingTokens.md, 12)
        XCTAssertEqual(DesignSpacingTokens.lg, 16)
        XCTAssertEqual(DesignSpacingTokens.xl, 24)
        XCTAssertEqual(DesignSpacingTokens.gutter, 16)
        XCTAssertEqual(DesignSpacingTokens.margin, 16)

        let scale = [
            DesignSpacingTokens.xs,
            DesignSpacingTokens.sm,
            DesignSpacingTokens.md,
            DesignSpacingTokens.lg,
            DesignSpacingTokens.xl
        ]
        XCTAssertEqual(scale, scale.sorted())
        XCTAssertEqual(Set(scale).count, scale.count)
        for value in scale + [DesignSpacingTokens.gutter, DesignSpacingTokens.margin] {
            XCTAssertEqual(value.truncatingRemainder(dividingBy: 4), 0)
        }
    }
}
