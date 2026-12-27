import Foundation
import XCTest
@testable import ProjectZD8

/// 損傷図マーカー重複選択・アクセシビリティ用の追加ローカライズキーの翻訳整合性を検証します。
final class MaintenanceDamageMarkerLocalizationTests: XCTestCase {
    /// 損傷図マーカー機能で使用する全 3 キーです。
    private static let expectedKeys = [
        "maintenance.damage.marker.group_accessibility",
        "maintenance.damage.marker.kind_unknown",
        "maintenance.damage.marker.menu_item",
    ]

    /// 追加した全 3 キーが 3 言語で翻訳済み・書式指定子一致・未訳コピーなしであることを検証します。
    ///
    /// 責務: `LocalizableCatalogChecker` とカタログ接頭辞比較により定義漏れや書式不整合がないことを確認します。
    func testDamageMarkerKeysAreTranslatedWithMatchingSpecifiers() throws {
        let checker = try LocalizableCatalogChecker()
        let catalogKeys = checker.catalogKeys(prefix: "maintenance.damage.marker.")

        XCTAssertEqual(catalogKeys, Self.expectedKeys)
        checker.assertDistinct(Self.expectedKeys, expectedCount: 3)
        checker.assertAll(Self.expectedKeys)

        for language in LocalizableCatalogChecker.languages {
            let groupFormat = try XCTUnwrap(
                checker.translation("maintenance.damage.marker.group_accessibility", language: language)
            )
            XCTAssertEqual(LocalizableCatalogChecker.specifiers(in: groupFormat), ["@", "lld"])

            let menuFormat = try XCTUnwrap(
                checker.translation("maintenance.damage.marker.menu_item", language: language)
            )
            XCTAssertEqual(LocalizableCatalogChecker.specifiers(in: menuFormat), ["@", "@"])
        }
    }
}
