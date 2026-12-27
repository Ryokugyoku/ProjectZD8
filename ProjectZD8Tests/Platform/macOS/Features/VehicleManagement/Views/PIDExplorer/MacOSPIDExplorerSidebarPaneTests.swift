#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `MacOSPIDExplorerSidebarPane` の過去セッション日時書式化とロケール追従を検証します。
final class MacOSPIDExplorerSidebarPaneTests: XCTestCase {
    /// 同一日時に対して `ja` / `en` / `es` の各言語ロケールで書式が変化することを検証します。
    ///
    /// 責務: `formattedSessionDate(_:locale:)` がアプリ内言語切替に応じて各言語の短縮日時を返すことを確認します。
    func testFormattedSessionDateChangesAcrossLanguageLocales() {
        let date = Date(timeIntervalSince1970: 1_705_320_000)

        let jaText = MacOSPIDExplorerSidebarPane.formattedSessionDate(date, locale: Locale(identifier: "ja"))
        let enText = MacOSPIDExplorerSidebarPane.formattedSessionDate(date, locale: Locale(identifier: "en"))
        let esText = MacOSPIDExplorerSidebarPane.formattedSessionDate(date, locale: Locale(identifier: "es"))

        XCTAssertFalse(jaText.isEmpty)
        XCTAssertFalse(enText.isEmpty)
        XCTAssertFalse(esText.isEmpty)
        XCTAssertNotEqual(jaText, enText)
        XCTAssertNotEqual(enText, esText)
        XCTAssertNotEqual(jaText, esText)

        XCTAssertTrue(jaText.contains("2024"), jaText)
        XCTAssertTrue(enText.contains("2024") && enText.contains("Jan"), enText)
        XCTAssertTrue(esText.contains("2024") && esText.lowercased().contains("ene"), esText)
    }

    /// 地域付きロケール `ja_JP` / `en_US` / `es_ES` でも日時表記が各地域書式へ追従することを検証します。
    ///
    /// 責務: 地域識別子付きロケールでも互いに異なる短縮日時文字列が生成されることを確認します。
    func testFormattedSessionDateChangesAcrossRegionalLocales() {
        let date = Date(timeIntervalSince1970: 1_705_320_000)

        let jaText = MacOSPIDExplorerSidebarPane.formattedSessionDate(date, locale: Locale(identifier: "ja_JP"))
        let enText = MacOSPIDExplorerSidebarPane.formattedSessionDate(date, locale: Locale(identifier: "en_US"))
        let esText = MacOSPIDExplorerSidebarPane.formattedSessionDate(date, locale: Locale(identifier: "es_ES"))

        XCTAssertFalse(jaText.isEmpty)
        XCTAssertFalse(enText.isEmpty)
        XCTAssertFalse(esText.isEmpty)
        XCTAssertNotEqual(jaText, enText)
        XCTAssertNotEqual(enText, esText)
        XCTAssertNotEqual(jaText, esText)
    }

    /// 境界日時（UNIX エポックと未来日時）で異なる出力が得られ、ロケール差も維持されることを検証します。
    ///
    /// 責務: 入力日時が反映されることと、2033 年日時の多言語書式変化を確認します。
    func testFormattedSessionDateReflectsDistinctAndBoundaryTimestamps() {
        let epoch = Date(timeIntervalSince1970: 0)
        let future = Date(timeIntervalSince1970: 2_000_000_000)

        let enEpoch = MacOSPIDExplorerSidebarPane.formattedSessionDate(epoch, locale: Locale(identifier: "en"))
        let enFuture = MacOSPIDExplorerSidebarPane.formattedSessionDate(future, locale: Locale(identifier: "en"))
        let jaFuture = MacOSPIDExplorerSidebarPane.formattedSessionDate(future, locale: Locale(identifier: "ja"))
        let esFuture = MacOSPIDExplorerSidebarPane.formattedSessionDate(future, locale: Locale(identifier: "es"))

        XCTAssertFalse(enEpoch.isEmpty)
        XCTAssertNotEqual(enEpoch, enFuture)
        XCTAssertTrue(jaFuture.contains("2033"), jaFuture)
        XCTAssertTrue(enFuture.contains("2033"), enFuture)
        XCTAssertTrue(esFuture.contains("2033"), esFuture)
        XCTAssertNotEqual(jaFuture, enFuture)
        XCTAssertNotEqual(enFuture, esFuture)
        XCTAssertNotEqual(jaFuture, esFuture)
    }
}
#endif
