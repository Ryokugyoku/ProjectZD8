import Foundation
import XCTest
@testable import ProjectZD8
#if os(iOS)
import ZD8Domain
#endif

/// iOS ガレージ車両カード右上操作メニューで使用する全ローカライズキーの翻訳整合性を検証します。
@MainActor
final class GarageVehicleCardActionsLocalizationTests: XCTestCase {
    /// メニューラベルおよびメニュー項目 4 件で使用する全 5 キーです。
    private static let expectedKeys = [
        "garage.vehicle_actions.menu.label",
        "analysis.hub.entry.button",
        "garage.pid_settings.open",
        "garage.edit",
        "garage.delete.action",
    ]

    /// メニュー用全 5 キーが `ja` / `en` / `es` で翻訳済みであり、各ロケールバンドルで実文言へ解決されることを検証します。
    ///
    /// 責務: 翻訳欠落・空文字・未訳コピー・書式指定子不一致がないこと、および iOS 側定義キーと一致することを確認します。
    func testVehicleCardActionKeysAreTranslatedAndResolvedInAllLanguages() throws {
        #if os(iOS)
        let presentationKeys = [IOSGarageVehicleCardPresentation.menuAccessibilityLabelKey]
            + IOSGarageVehicleCardPresentation.menuSections(for: VehicleID())
                .flatMap(\.items)
                .map(\.titleKey)
        XCTAssertEqual(presentationKeys, Self.expectedKeys)
        #endif

        let checker = try LocalizableCatalogChecker()
        checker.assertDistinct(Self.expectedKeys, expectedCount: 5)
        checker.assertAll(Self.expectedKeys)

        let locales: [(language: String, locale: Locale)] = [
            ("ja", Locale(identifier: "ja_JP")),
            ("en", Locale(identifier: "en_US")),
            ("es", Locale(identifier: "es_ES")),
        ]
        for (language, locale) in locales {
            let bundle = GaragePresentationContent.resolvedBundle(for: locale)
            for key in Self.expectedKeys {
                let resolved = bundle.localizedString(forKey: key, value: nil, table: nil)
                let expected = try XCTUnwrap(checker.translation(key, language: language), "\(key) [\(language)]")
                XCTAssertEqual(resolved, expected, "\(key) [\(language)]")
                XCTAssertNotEqual(resolved, key, "\(key) [\(language)] が未解決です")
            }
        }
    }
}
