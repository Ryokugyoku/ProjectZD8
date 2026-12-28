#if os(iOS)
import CoreGraphics
import XCTest
@testable import ProjectZD8

/// iOS の初回自動記録方法選択画面で用いる表示寸法定数を検証します。
final class IOSAutomaticRecordingChoiceMetricsTests: XCTestCase {
    /// 余白と間隔が `DesignSpacingTokens` と整合し、要素階層に沿った大きさであることを検証します。
    ///
    /// 責務: セクション間隔・選択肢間隔・余白が DesignSystem トークン準拠で正値であることを確認します。
    func testSpacingAndPaddingAlignWithDesignTokens() {
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.sectionSpacing, DesignSpacingTokens.xl)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.optionSpacing, DesignSpacingTokens.md)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.horizontalPadding, DesignSpacingTokens.lg)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.topPadding, DesignSpacingTokens.xl)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.bottomPadding, DesignSpacingTokens.xl)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.headingSpacing, DesignSpacingTokens.md)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.optionPadding, DesignSpacingTokens.lg)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.optionContentSpacing, DesignSpacingTokens.md)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.optionTextSpacing, DesignSpacingTokens.xs)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.optionSpacerMinLength, DesignSpacingTokens.xs)

        XCTAssertGreaterThan(
            IOSAutomaticRecordingChoiceMetrics.sectionSpacing,
            IOSAutomaticRecordingChoiceMetrics.optionSpacing
        )
        XCTAssertGreaterThan(
            IOSAutomaticRecordingChoiceMetrics.optionContentSpacing,
            IOSAutomaticRecordingChoiceMetrics.optionTextSpacing
        )
    }

    /// 選択肢ボタンの最小高さとアイコン寸法が Apple HIG の最小タップ領域（44pt 以上）を満たすことを検証します。
    ///
    /// 責務: 押しやすい選択肢サイズとアイコン・フォント寸法の包含関係を確認します。
    func testTouchTargetAndIconDimensionsMeetHIGBounds() {
        XCTAssertGreaterThanOrEqual(IOSAutomaticRecordingChoiceMetrics.optionMinHeight, 44)
        XCTAssertGreaterThanOrEqual(IOSAutomaticRecordingChoiceMetrics.optionIconSize, 44)
        XCTAssertGreaterThanOrEqual(
            IOSAutomaticRecordingChoiceMetrics.optionMinHeight,
            IOSAutomaticRecordingChoiceMetrics.optionIconSize
        )

        XCTAssertGreaterThan(
            IOSAutomaticRecordingChoiceMetrics.heroIconSize,
            IOSAutomaticRecordingChoiceMetrics.optionIconSize
        )
        XCTAssertGreaterThan(IOSAutomaticRecordingChoiceMetrics.heroIconFontSize, 0)
        XCTAssertLessThan(
            IOSAutomaticRecordingChoiceMetrics.heroIconFontSize,
            IOSAutomaticRecordingChoiceMetrics.heroIconSize
        )
        XCTAssertGreaterThan(IOSAutomaticRecordingChoiceMetrics.optionIconFontSize, 0)
        XCTAssertLessThan(
            IOSAutomaticRecordingChoiceMetrics.optionIconFontSize,
            IOSAutomaticRecordingChoiceMetrics.optionIconSize
        )
        XCTAssertGreaterThan(
            IOSAutomaticRecordingChoiceMetrics.heroIconFontSize,
            IOSAutomaticRecordingChoiceMetrics.optionIconFontSize
        )
    }

    /// 角丸半径と背景不透明度が有効範囲内で `DesignRadiusTokens` と整合することを検証します。
    ///
    /// 責務: アイコン・カード角丸および半透明背景不透明度の境界妥当性を確認します。
    func testCornerRadiiAndOpacitiesAreWithinValidBounds() {
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.heroIconCornerRadius, DesignRadiusTokens.lg)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.optionCornerRadius, DesignRadiusTokens.lg)
        XCTAssertLessThanOrEqual(
            IOSAutomaticRecordingChoiceMetrics.heroIconCornerRadius,
            IOSAutomaticRecordingChoiceMetrics.heroIconSize / 2
        )

        XCTAssertGreaterThan(IOSAutomaticRecordingChoiceMetrics.heroIconFillOpacity, 0)
        XCTAssertLessThanOrEqual(IOSAutomaticRecordingChoiceMetrics.heroIconFillOpacity, 0.3)
        XCTAssertGreaterThan(IOSAutomaticRecordingChoiceMetrics.optionIconFillOpacity, 0)
        XCTAssertLessThanOrEqual(IOSAutomaticRecordingChoiceMetrics.optionIconFillOpacity, 0.3)
    }

    /// 新設したセクション見出しと GPS 走行ルートカードの各メトリクスがトークン整合・正値・操作領域基準を満たすことを検証します。
    ///
    /// 責務: `sectionHeaderSpacing` と `route*` 定数の DesignSystem トークン一致、親子間隔階層、アイコン比率および最小領域を確認します。
    func testRouteCardAndSectionHeaderMetricsAlignWithDesignTokens() {
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.sectionHeaderSpacing, DesignSpacingTokens.sm)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.routeCardPadding, DesignSpacingTokens.lg)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.routeCardCornerRadius, DesignRadiusTokens.lg)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.routeCardSpacing, DesignSpacingTokens.md)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.routeTextSpacing, DesignSpacingTokens.xs)
        XCTAssertEqual(IOSAutomaticRecordingChoiceMetrics.routeIconCornerRadius, DesignRadiusTokens.standard)

        XCTAssertGreaterThan(IOSAutomaticRecordingChoiceMetrics.sectionHeaderSpacing, 0)
        XCTAssertGreaterThan(
            IOSAutomaticRecordingChoiceMetrics.sectionSpacing,
            IOSAutomaticRecordingChoiceMetrics.sectionHeaderSpacing
        )
        XCTAssertGreaterThanOrEqual(
            IOSAutomaticRecordingChoiceMetrics.routeCardPadding,
            IOSAutomaticRecordingChoiceMetrics.routeCardSpacing
        )
        XCTAssertGreaterThan(
            IOSAutomaticRecordingChoiceMetrics.routeCardSpacing,
            IOSAutomaticRecordingChoiceMetrics.routeTextSpacing
        )

        XCTAssertGreaterThan(IOSAutomaticRecordingChoiceMetrics.routeIconSize, 0)
        XCTAssertGreaterThan(IOSAutomaticRecordingChoiceMetrics.routeIconFontSize, 0)
        XCTAssertLessThan(
            IOSAutomaticRecordingChoiceMetrics.routeIconFontSize,
            IOSAutomaticRecordingChoiceMetrics.routeIconSize
        )
        XCTAssertLessThanOrEqual(
            IOSAutomaticRecordingChoiceMetrics.routeIconCornerRadius,
            IOSAutomaticRecordingChoiceMetrics.routeIconSize / 2
        )
        XCTAssertGreaterThan(IOSAutomaticRecordingChoiceMetrics.routeIconFillOpacity, 0)
        XCTAssertLessThanOrEqual(IOSAutomaticRecordingChoiceMetrics.routeIconFillOpacity, 0.3)

        let minimumRouteCardHeight =
            IOSAutomaticRecordingChoiceMetrics.routeCardPadding * 2 + IOSAutomaticRecordingChoiceMetrics.routeIconSize
        XCTAssertGreaterThanOrEqual(minimumRouteCardHeight, 44)
    }
}
#endif
