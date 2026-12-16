import SwiftUI
import XCTest
@testable import ProjectZD8

/// `DesignTypographyTokens` のフォント定義と等幅数字モディファイア適用を検証します。
@MainActor
final class DesignTypographyTokensTests: XCTestCase {
    /// 全 11 種類のタイポグラフィトークンが規定の Dynamic Type フォントとして定義されていることを検証します。
    ///
    /// 責務: `displayTitle` 〜 `kpiUnit` の全定義値が意図したウェイト・デザイン・重複なしで構成されることを確認します。
    func testTypographyTokensExposeExpectedDistinctFonts() {
        XCTAssertEqual(DesignTypographyTokens.displayTitle, .largeTitle.weight(.bold))
        XCTAssertEqual(DesignTypographyTokens.screenTitle, .title.weight(.semibold))
        XCTAssertEqual(DesignTypographyTokens.sectionTitle, .title3.weight(.semibold))
        XCTAssertEqual(DesignTypographyTokens.cardTitle, .headline)
        XCTAssertEqual(DesignTypographyTokens.body, .body)
        XCTAssertEqual(DesignTypographyTokens.callout, .callout)
        XCTAssertEqual(DesignTypographyTokens.subheadline, .subheadline)
        XCTAssertEqual(DesignTypographyTokens.footnote, .footnote)
        XCTAssertEqual(DesignTypographyTokens.caption, .caption)
        XCTAssertEqual(DesignTypographyTokens.kpiValue, .system(.title, design: .rounded, weight: .bold).monospacedDigit())
        XCTAssertEqual(DesignTypographyTokens.kpiUnit, .caption.weight(.semibold))

        let allTokens = [
            DesignTypographyTokens.displayTitle,
            DesignTypographyTokens.screenTitle,
            DesignTypographyTokens.sectionTitle,
            DesignTypographyTokens.cardTitle,
            DesignTypographyTokens.body,
            DesignTypographyTokens.callout,
            DesignTypographyTokens.subheadline,
            DesignTypographyTokens.footnote,
            DesignTypographyTokens.caption,
            DesignTypographyTokens.kpiValue,
            DesignTypographyTokens.kpiUnit
        ]
        XCTAssertEqual(Set(allTokens).count, 11)
    }

    /// `View.designNumericFont(_:)` が既定値と明示フォントの双方で View へ適用できることを検証します。
    ///
    /// 責務: `designNumericFont()` および引数指定版の修飾結果を生成しレイアウト可能であることを確認します。
    func testDesignNumericFontModifierAppliesToViews() {
        let defaultNumericView = Text("123.4").designNumericFont()
        let kpiNumericView = Text("4200").designNumericFont(DesignTypographyTokens.kpiValue)

        let defaultRenderer = ImageRenderer(content: defaultNumericView)
        defaultRenderer.proposedSize = ProposedViewSize(width: 120, height: 40)
        let kpiRenderer = ImageRenderer(content: kpiNumericView)
        kpiRenderer.proposedSize = ProposedViewSize(width: 120, height: 40)
        XCTAssertNotNil(defaultRenderer.cgImage)
        XCTAssertNotNil(kpiRenderer.cgImage)
    }
}
