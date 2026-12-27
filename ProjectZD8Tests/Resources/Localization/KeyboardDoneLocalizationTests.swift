import Foundation
import XCTest
@testable import ProjectZD8

/// キーボード完了ツールバーで使用する `"common.done"` ローカライズキーの翻訳整合性を検証します。
@MainActor
final class KeyboardDoneLocalizationTests: XCTestCase {
    /// `KeyboardDoneToolbarConfiguration.defaultTitleKey` が `ja` / `en` / `es` で正しく定義・解決されることを検証します。
    ///
    /// 責務: 翻訳欠落・空文字・未訳コピー・書式指定子不一致がなく、各ロケールバンドルから実文言が引けることを確認します。
    func testCommonDoneKeyIsTranslatedAndResolvedInAllLanguages() throws {
        let key = KeyboardDoneToolbarConfiguration.defaultTitleKey
        XCTAssertEqual(key, "common.done")

        let checker = try LocalizableCatalogChecker()
        checker.assertAll([key])

        let expectedByLanguage: [(language: String, locale: Locale, expected: String)] = [
            ("ja", Locale(identifier: "ja_JP"), "完了"),
            ("en", Locale(identifier: "en_US"), "Done"),
            ("es", Locale(identifier: "es_ES"), "Listo")
        ]

        for entry in expectedByLanguage {
            let catalogTranslation = try XCTUnwrap(
                checker.translation(key, language: entry.language),
                "\(key) [\(entry.language)]"
            )
            XCTAssertEqual(catalogTranslation, entry.expected, "\(key) [\(entry.language)]")

            let bundle = GaragePresentationContent.resolvedBundle(for: entry.locale)
            let resolved = bundle.localizedString(forKey: key, value: nil, table: nil)
            XCTAssertEqual(resolved, entry.expected, "\(key) [\(entry.language)]")
            XCTAssertNotEqual(resolved, key, "\(key) [\(entry.language)] が未解決です")
        }
    }
}
