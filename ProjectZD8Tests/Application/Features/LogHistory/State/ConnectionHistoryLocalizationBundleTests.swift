import Foundation
import XCTest
@testable import ProjectZD8

/// 接続履歴機能の `.lproj` バンドル解決とローカライズ文字列取得を検証します。
@MainActor
final class ConnectionHistoryLocalizationBundleTests: XCTestCase {
    /// `.main` 以外のカスタムバンドルを渡した場合はそのまま返します。
    ///
    /// 責務: テスト用など独自 `baseBundle` が `.lproj` 解決で上書きされないことを確認します。
    func testResolvedBundleReturnsNonMainBaseBundleDirectly() {
        let customBundle = Bundle(for: ConnectionHistoryLocalizationBundleTests.self)

        let resolved = ConnectionHistoryLocalizationBundle.resolvedBundle(
            for: Locale(identifier: "ja_JP"),
            baseBundle: customBundle
        )

        XCTAssertEqual(resolved, customBundle)
    }

    /// システム現在ロケール指定時は `.main` バンドルをそのまま返します。
    ///
    /// 責務: `.autoupdatingCurrent` と `.current` の両方で `Bundle.main` が返ることを確認します。
    func testResolvedBundleReturnsMainForSystemCurrentLocales() {
        XCTAssertEqual(
            ConnectionHistoryLocalizationBundle.resolvedBundle(for: .autoupdatingCurrent, baseBundle: .main),
            Bundle.main
        )
        XCTAssertEqual(
            ConnectionHistoryLocalizationBundle.resolvedBundle(for: .current, baseBundle: .main),
            Bundle.main
        )
    }

    /// 明示的な `ja` / `en` / `es` ロケールで各言語の文字列を解決します。
    ///
    /// 責務: 地域付き識別子と言語コードのみの両方で正しい `.lproj` バンドルから文言を取得できることを確認します。
    func testResolvedBundleAndLocalizedStringResolveSupportedLocales() {
        let expectations: [(String, String, String, String)] = [
            ("ja_JP", "未記録", "%@件", "危険な操作"),
            ("ja", "未記録", "%@件", "危険な操作"),
            ("en_US", "Not Recorded", "%@ records", "Danger zone"),
            ("en", "Not Recorded", "%@ records", "Danger zone"),
            ("es_ES", "Sin registro", "%@ registros", "Zona de peligro"),
            ("es", "Sin registro", "%@ registros", "Zona de peligro")
        ]

        for (identifier, unrecorded, recordFormat, dangerTitle) in expectations {
            let locale = Locale(identifier: identifier)
            XCTAssertEqual(
                ConnectionHistoryLocalizationBundle.localizedString("history.distance.unrecorded", locale: locale),
                unrecorded,
                identifier
            )
            XCTAssertEqual(
                ConnectionHistoryLocalizationBundle.localizedString("history.raw.records.count", locale: locale),
                recordFormat,
                identifier
            )
            XCTAssertEqual(
                ConnectionHistoryLocalizationBundle.localizedString("history.detail.danger.title", locale: locale),
                dangerTitle,
                identifier
            )
        }
    }

    /// 存在しないロケールや空識別子・未登録キーでも安全にフォールバックします。
    ///
    /// 責務: 未知ロケールと空文字識別子で登録済み実翻訳文言へフォールバックし、未登録キーはキー自体を返すことを確認します。
    func testLocalizedStringFallbacksForUnknownOrEmptyLocaleAndMissingKey() {
        let validTranslations: Set<String> = ["未記録", "Not Recorded", "Sin registro"]
        for identifier in ["zz_ZZ", ""] {
            let resolved = ConnectionHistoryLocalizationBundle.localizedString(
                "history.distance.unrecorded",
                locale: Locale(identifier: identifier)
            )
            XCTAssertNotEqual(resolved, "history.distance.unrecorded", identifier)
            XCTAssertTrue(validTranslations.contains(resolved), "\(identifier): \(resolved)")
        }

        let customBundle = Bundle(for: ConnectionHistoryLocalizationBundleTests.self)
        XCTAssertEqual(
            ConnectionHistoryLocalizationBundle.localizedString(
                "nonexistent.history.localization.key",
                locale: Locale(identifier: "ja_JP")
            ),
            "nonexistent.history.localization.key"
        )
        XCTAssertEqual(
            ConnectionHistoryLocalizationBundle.localizedString(
                "history.distance.unrecorded",
                locale: Locale(identifier: "ja_JP"),
                baseBundle: customBundle
            ),
            "history.distance.unrecorded"
        )
    }
}
