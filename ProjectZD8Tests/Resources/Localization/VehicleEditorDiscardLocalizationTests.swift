import Foundation
import XCTest
@testable import ProjectZD8

/// 車両エディタの未保存変更破棄確認アラート用ローカライズキーの翻訳整合性を検証します。
@MainActor
final class VehicleEditorDiscardLocalizationTests: XCTestCase {
    /// `VehicleEditorDiscardConfirmation.alertContent` の全 4 キーが `ja` / `en` / `es` で正しく定義・解決されることを検証します。
    ///
    /// 責務: 翻訳欠落・空文字・未訳コピー・書式指定子不一致がなく、各ロケールバンドルで実文言が引けることを確認します。
    func testDiscardAlertKeysAreTranslatedAndResolvedInAllLanguages() throws {
        let content = VehicleEditorDiscardConfirmation.alertContent
        let keys = [
            content.titleKey,
            content.messageKey,
            content.discardActionKey,
            content.keepEditingKey
        ]

        let checker = try LocalizableCatalogChecker()
        checker.assertDistinct(keys, expectedCount: 4)
        checker.assertAll(keys)

        let locales: [(language: String, locale: Locale)] = [
            ("ja", Locale(identifier: "ja_JP")),
            ("en", Locale(identifier: "en_US")),
            ("es", Locale(identifier: "es_ES"))
        ]
        for (language, locale) in locales {
            let bundle = GaragePresentationContent.resolvedBundle(for: locale)
            for key in keys {
                let resolved = bundle.localizedString(forKey: key, value: nil, table: nil)
                let expected = try XCTUnwrap(checker.translation(key, language: language), "\(key) [\(language)]")
                XCTAssertEqual(resolved, expected, "\(key) [\(language)]")
                XCTAssertNotEqual(resolved, key, "\(key) [\(language)] が未解決です")
            }
        }
    }
}
