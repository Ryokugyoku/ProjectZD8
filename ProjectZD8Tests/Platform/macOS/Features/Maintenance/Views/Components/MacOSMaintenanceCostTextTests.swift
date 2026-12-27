#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `MacOSMaintenanceCostText` の通貨コード解決とロケール別費用書式を検証します。
final class MacOSMaintenanceCostTextTests: XCTestCase {
    /// 地域付きロケールから期待される ISO 4217 通貨コードが解決されることを検証します。
    ///
    /// 責務: `ja_JP` / `en_US` / `es_ES` の各ロケールがそれぞれ `JPY` / `USD` / `EUR` を返すことを確認します。
    func testCurrencyCodeResolvesRegionalLocales() {
        XCTAssertEqual(MacOSMaintenanceCostText.currencyCode(for: Locale(identifier: "ja_JP")), "JPY")
        XCTAssertEqual(MacOSMaintenanceCostText.currencyCode(for: Locale(identifier: "en_US")), "USD")
        XCTAssertEqual(MacOSMaintenanceCostText.currencyCode(for: Locale(identifier: "es_ES")), "EUR")
    }

    /// 地域コードを含まないロケールでは `"JPY"` へフォールバックすることを検証します。
    ///
    /// 責務: 言語コードのみの `ja` / `en` / `es` および未指定ロケールで安全に `"JPY"` が返ることを確認します。
    func testCurrencyCodeFallsBackToJPYWhenRegionIsOmitted() {
        XCTAssertEqual(MacOSMaintenanceCostText.currencyCode(for: Locale(identifier: "ja")), "JPY")
        XCTAssertEqual(MacOSMaintenanceCostText.currencyCode(for: Locale(identifier: "en")), "JPY")
        XCTAssertEqual(MacOSMaintenanceCostText.currencyCode(for: Locale(identifier: "es")), "JPY")
        XCTAssertEqual(MacOSMaintenanceCostText.currencyCode(for: Locale(identifier: "und")), "JPY")
    }

    /// 地域付きロケール切替で費用文字列の通貨記号と数値書式が実際に変化することを検証します。
    ///
    /// 責務: `ja_JP` / `en_US` / `es_ES` で出力文字列が互いに異なり、各通貨と区切り書式が反映されることを確認します。
    func testFormattedCostTextChangesAcrossRegionalLocales() {
        let cost = Decimal(1234)

        let jaText = MacOSMaintenanceCostText.formattedCostText(cost, locale: Locale(identifier: "ja_JP"))
        let enText = MacOSMaintenanceCostText.formattedCostText(cost, locale: Locale(identifier: "en_US"))
        let esText = MacOSMaintenanceCostText.formattedCostText(cost, locale: Locale(identifier: "es_ES"))

        XCTAssertFalse(jaText.isEmpty)
        XCTAssertFalse(enText.isEmpty)
        XCTAssertFalse(esText.isEmpty)
        XCTAssertNotEqual(jaText, enText)
        XCTAssertNotEqual(enText, esText)
        XCTAssertNotEqual(jaText, esText)

        XCTAssertTrue(jaText.contains("¥") || jaText.contains("￥"), jaText)
        XCTAssertTrue(jaText.contains("1,234"), jaText)
        XCTAssertTrue(enText.contains("$") && enText.contains("1,234.00"), enText)
        XCTAssertTrue(esText.contains("€") && esText.contains(",00"), esText)
    }

    /// 地域コードなしロケールでは `"JPY"` フォールバックしつつ各言語の書式へ追従することを検証します。
    ///
    /// 責務: `ja` / `en` / `es` でドルやユーロに化けず円通貨として書式化され、言語間の書式差が反映されることを確認します。
    func testFormattedCostTextUsesJPYFallbackForLanguageOnlyLocales() {
        let cost = Decimal(1500)

        let jaText = MacOSMaintenanceCostText.formattedCostText(cost, locale: Locale(identifier: "ja"))
        let enText = MacOSMaintenanceCostText.formattedCostText(cost, locale: Locale(identifier: "en"))
        let esText = MacOSMaintenanceCostText.formattedCostText(cost, locale: Locale(identifier: "es"))

        for text in [jaText, enText, esText] {
            XCTAssertFalse(text.isEmpty)
            XCTAssertFalse(text.contains("$"), text)
            XCTAssertFalse(text.contains("€"), text)
            XCTAssertTrue(text.contains("¥") || text.contains("￥") || text.contains("JPY"), text)
        }
        XCTAssertTrue(jaText.contains("1,500"), jaText)
        XCTAssertTrue(enText.contains("1,500"), enText)
        XCTAssertTrue(esText.contains("1500") || esText.contains("1.500"), esText)
        XCTAssertNotEqual(jaText, esText)
        XCTAssertNotEqual(enText, esText)
    }

    /// ゼロ円および小数を含む費用の境界値でも正しく整形されることを検証します。
    ///
    /// 責務: `0` と小数点付き金額（`99.95`）が各ロケールの通貨規則に従って出力されることを確認します。
    func testFormattedCostTextHandlesZeroAndFractionalAmounts() throws {
        let jaZero = MacOSMaintenanceCostText.formattedCostText(.zero, locale: Locale(identifier: "ja_JP"))
        let enZero = MacOSMaintenanceCostText.formattedCostText(.zero, locale: Locale(identifier: "en_US"))

        XCTAssertTrue(jaZero.contains("0"), jaZero)
        XCTAssertTrue(enZero.contains("0.00"), enZero)
        XCTAssertNotEqual(jaZero, enZero)

        let fractional = try XCTUnwrap(Decimal(string: "99.95"))
        let enFractional = MacOSMaintenanceCostText.formattedCostText(fractional, locale: Locale(identifier: "en_US"))
        let esFractional = MacOSMaintenanceCostText.formattedCostText(fractional, locale: Locale(identifier: "es_ES"))

        XCTAssertTrue(enFractional.contains("$") && enFractional.contains("99.95"), enFractional)
        XCTAssertTrue(esFractional.contains("€") && esFractional.contains("99,95"), esFractional)
        XCTAssertNotEqual(enFractional, esFractional)
    }
}
#endif
