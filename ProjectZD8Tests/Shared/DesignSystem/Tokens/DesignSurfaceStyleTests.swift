import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import XCTest
@testable import ProjectZD8

/// `DesignSurfaceStyle` の階層分離プロパティ・等値性・View 適用を検証します。
@MainActor
final class DesignSurfaceStyleTests: XCTestCase {
    /// 操作層（Control Layer）スタイルが規定の既定値とカスタム引数を保持することを検証します。
    ///
    /// 責務: `.controlGlass` および `.controlGlass(cornerRadius:isInteractive:tint:)` の各プロパティを確認します。
    func testControlGlassPropertiesAndCustomParameters() {
        let defaultGlass = DesignSurfaceStyle.controlGlass
        XCTAssertEqual(defaultGlass.layer, .control)
        XCTAssertEqual(defaultGlass.cornerRadius, DesignRadiusTokens.glassPill)
        XCTAssertTrue(defaultGlass.isInteractive)
        XCTAssertNil(defaultGlass.tint)
        XCTAssertEqual(defaultGlass, .controlGlass())

        let customGlass = DesignSurfaceStyle.controlGlass(
            cornerRadius: DesignRadiusTokens.capsule,
            isInteractive: false,
            tint: DesignColorTokens.accentCyan
        )
        XCTAssertEqual(customGlass.layer, .control)
        XCTAssertEqual(customGlass.cornerRadius, DesignRadiusTokens.capsule)
        XCTAssertFalse(customGlass.isInteractive)
        XCTAssertEqual(customGlass.tint, DesignColorTokens.accentCyan)
    }

    /// 情報層（Content Layer）のカード・グループスタイルが規定プロパティを保持することを検証します。
    ///
    /// 責務: `.contentCard` と `.contentGrouped` の既定値・カスタム角丸・非インタラクティブ性・ティント不在を確認します。
    func testContentCardAndGroupedProperties() {
        let defaultCard = DesignSurfaceStyle.contentCard
        XCTAssertEqual(defaultCard.layer, .content)
        XCTAssertEqual(defaultCard.cornerRadius, DesignRadiusTokens.md)
        XCTAssertFalse(defaultCard.isInteractive)
        XCTAssertNil(defaultCard.tint)
        XCTAssertEqual(defaultCard, .contentCard())

        let customCard = DesignSurfaceStyle.contentCard(cornerRadius: DesignRadiusTokens.lg)
        XCTAssertEqual(customCard.layer, .content)
        XCTAssertEqual(customCard.cornerRadius, DesignRadiusTokens.lg)

        let defaultGrouped = DesignSurfaceStyle.contentGrouped
        XCTAssertEqual(defaultGrouped.layer, .content)
        XCTAssertEqual(defaultGrouped.cornerRadius, DesignRadiusTokens.lg)
        XCTAssertFalse(defaultGrouped.isInteractive)
        XCTAssertNil(defaultGrouped.tint)
        XCTAssertEqual(defaultGrouped, .contentGrouped())

        let customGrouped = DesignSurfaceStyle.contentGrouped(cornerRadius: DesignRadiusTokens.xl)
        XCTAssertEqual(customGrouped.layer, .content)
        XCTAssertEqual(customGrouped.cornerRadius, DesignRadiusTokens.xl)
    }

    /// `Hashable` 等値性がバリアントと全パラメータの差異を識別することを検証します。
    ///
    /// 責務: 同値スタイルの重複排除と、レイヤー・角丸・インタラクティブ性・ティント違いの非等値性を確認します。
    func testHashableEqualityDistinguishesVariantsAndParameters() {
        let sameFirst = DesignSurfaceStyle.controlGlass(
            cornerRadius: DesignRadiusTokens.button,
            isInteractive: true,
            tint: DesignColorTokens.connectedGreen
        )
        let sameSecond = DesignSurfaceStyle.controlGlass(
            cornerRadius: DesignRadiusTokens.button,
            isInteractive: true,
            tint: DesignColorTokens.connectedGreen
        )
        let differentInteractive = DesignSurfaceStyle.controlGlass(
            cornerRadius: DesignRadiusTokens.button,
            isInteractive: false,
            tint: DesignColorTokens.connectedGreen
        )
        let cardSameRadius = DesignSurfaceStyle.contentCard(cornerRadius: DesignRadiusTokens.lg)
        let groupedSameRadius = DesignSurfaceStyle.contentGrouped(cornerRadius: DesignRadiusTokens.lg)

        XCTAssertEqual(sameFirst, sameSecond)
        XCTAssertNotEqual(sameFirst, differentInteractive)
        XCTAssertNotEqual(cardSameRadius, groupedSameRadius)

        let uniqueSet: Set<DesignSurfaceStyle> = [
            sameFirst,
            sameSecond,
            differentInteractive,
            cardSameRadius,
            groupedSameRadius
        ]
        XCTAssertEqual(uniqueSet.count, 4)
    }

    /// `View.designSurface(_:)` が操作層・情報層の各スタイルで View へ適用・レイアウト評価できることを検証します。
    ///
    /// 責務: カプセル／角丸グラスおよびカード／グループサーフェスがホスティングおよび描画評価できることを確認します。
    func testDesignSurfaceModifierAppliesAllStyles() throws {
        let baseContent = Text("Surface").padding(DesignSpacingTokens.sm)
        let baselineSize = measuredSize(of: baseContent)
        XCTAssertGreaterThan(baselineSize.width, 0)
        XCTAssertGreaterThan(baselineSize.height, 0)

        let cardView = baseContent.designSurface(.contentCard)
        let groupedView = baseContent.designSurface(.contentGrouped)
        let glassPillView = baseContent.designSurface(.controlGlass)
        let glassCapsuleView = baseContent.designSurface(
            .controlGlass(
                cornerRadius: DesignRadiusTokens.capsule,
                isInteractive: false,
                tint: DesignColorTokens.accentCyan
            )
        )

        for styledSize in [
            measuredSize(of: cardView),
            measuredSize(of: groupedView),
            measuredSize(of: glassPillView),
            measuredSize(of: glassCapsuleView)
        ] {
            XCTAssertGreaterThanOrEqual(styledSize.width, baselineSize.width)
            XCTAssertGreaterThanOrEqual(styledSize.height, baselineSize.height)
        }

        let cardRenderer = ImageRenderer(content: cardView)
        cardRenderer.proposedSize = ProposedViewSize(width: 120, height: 40)
        let groupedRenderer = ImageRenderer(content: groupedView)
        groupedRenderer.proposedSize = ProposedViewSize(width: 120, height: 40)

        let cardImage = try XCTUnwrap(cardRenderer.cgImage)
        let groupedImage = try XCTUnwrap(groupedRenderer.cgImage)
        XCTAssertGreaterThan(cardImage.width, 0)
        XCTAssertGreaterThan(cardImage.height, 0)
        XCTAssertGreaterThan(groupedImage.width, 0)
        XCTAssertGreaterThan(groupedImage.height, 0)
    }

    /// プラットフォームのホスティングコントローラでビューの適合サイズを計測します。
    ///
    /// 責務: モディファイア適用済みビューを実際にレイアウト解決し、描画寸法を返します。
    private func measuredSize<Content: View>(of view: Content) -> CGSize {
        let proposal = CGSize(width: 240, height: 120)
        #if canImport(UIKit)
        return UIHostingController(rootView: view).sizeThatFits(in: proposal)
        #elseif canImport(AppKit)
        return NSHostingController(rootView: view).sizeThatFits(in: proposal)
        #else
        return .zero
        #endif
    }
}
