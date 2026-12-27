#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `IOSMaintenanceRecordCard` のロケール追従通貨解決ロジックを検証します。
final class IOSMaintenanceRecordCardTests: XCTestCase {
    /// 地域コード付きロケールでは、各地域の ISO 4217 通貨コードへ解決されます。
    ///
    /// 責務: `ja_JP`・`en_US`・`es_ES` でそれぞれ `JPY`・`USD`・`EUR` を返し、互いに異なることを確認します。
    func testCurrencyCodeResolvesRegionSpecificCodes() {
        let jaCode = IOSMaintenanceRecordCard.currencyCode(for: Locale(identifier: "ja_JP"))
        let enCode = IOSMaintenanceRecordCard.currencyCode(for: Locale(identifier: "en_US"))
        let esCode = IOSMaintenanceRecordCard.currencyCode(for: Locale(identifier: "es_ES"))

        XCTAssertEqual(jaCode, "JPY")
        XCTAssertEqual(enCode, "USD")
        XCTAssertEqual(esCode, "EUR")
        XCTAssertEqual(Set([jaCode, enCode, esCode]).count, 3)
    }

    /// 地域コードを持たない言語コードのみのロケールでは、`"JPY"` へ安全にフォールバックします。
    ///
    /// 責務: `ja`・`en`・`es` や `und` 指定時に `locale.currency` が `nil` でも `"JPY"` が返ることを確認します。
    func testCurrencyCodeFallsBackToJPYWhenRegionIsOmitted() {
        for identifier in ["ja", "en", "es", "und"] {
            let code = IOSMaintenanceRecordCard.currencyCode(for: Locale(identifier: identifier))
            XCTAssertEqual(code, "JPY", "identifier=\(identifier)")
        }
    }

    /// 解決した通貨コードとロケールを組み合わせた書式化が、0 円・小数費用で地域ごとに切り替わります。
    ///
    /// 責務: `ja_JP`・`en_US`・`es_ES` の通貨コード解決結果で `Decimal` を整形すると表記が変化し、0 や小数も欠落しないことを確認します。
    func testCurrencyFormattingChangesAcrossLocalesForZeroAndDecimalAmounts() throws {
        let locales = ["ja_JP", "en_US", "es_ES"].map { Locale(identifier: $0) }
        let decimalCost = try XCTUnwrap(Decimal(string: "1234.50"))

        let zeroOutputs = locales.map { locale in
            let code = IOSMaintenanceRecordCard.currencyCode(for: locale)
            return Decimal.zero.formatted(.currency(code: code).locale(locale))
        }
        let decimalOutputs = locales.map { locale in
            let code = IOSMaintenanceRecordCard.currencyCode(for: locale)
            return decimalCost.formatted(.currency(code: code).locale(locale))
        }

        XCTAssertEqual(Set(zeroOutputs).count, 3)
        XCTAssertEqual(Set(decimalOutputs).count, 3)
        XCTAssertTrue(zeroOutputs[0].contains("¥"))
        XCTAssertTrue(zeroOutputs[1].contains("$"))
        XCTAssertTrue(zeroOutputs[2].contains("€"))
        XCTAssertTrue(decimalOutputs[0].contains("¥"))
        XCTAssertTrue(decimalOutputs[1].contains("50"))
        XCTAssertTrue(decimalOutputs[2].contains("50"))
    }

    /// 言語のみロケールで `"JPY"` フォールバックしつつロケール書式を適用すると、各言語の表記に追従します。
    ///
    /// 責務: `ja`・`en`・`es` で通貨コードが `"JPY"` のまま、通貨記号や表記スタイルが崩れず整形されることを確認します。
    func testLanguageOnlyLocaleUsesJPYFallbackWithoutLosingAmount() {
        let cost = Decimal(2500)
        for identifier in ["ja", "en", "es"] {
            let locale = Locale(identifier: identifier)
            let code = IOSMaintenanceRecordCard.currencyCode(for: locale)
            let formatted = cost.formatted(.currency(code: code).locale(locale))

            XCTAssertEqual(code, "JPY")
            XCTAssertFalse(formatted.isEmpty)
            XCTAssertTrue(formatted.contains("2") && formatted.contains("500"), formatted)
        }
    }
}
#endif
