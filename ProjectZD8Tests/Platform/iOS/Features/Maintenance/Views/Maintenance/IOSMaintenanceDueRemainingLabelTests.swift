#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `IOSMaintenanceDueRemainingLabel` のロケール追従文言整形ロジックを検証します。
final class IOSMaintenanceDueRemainingLabelTests: XCTestCase {
    private let jaLocale = Locale(identifier: "ja")
    private let enLocale = Locale(identifier: "en")
    private let esLocale = Locale(identifier: "es")

    /// 残り距離（km）の文言と単位・数値書式が `ja` / `en` / `es` の言語切替に追従します。
    ///
    /// 責務: `kilometers` が非 `nil` の場合に 3 言語で異なるローカライズ文言・桁区切り・単位が出力されることを確認します。
    func testFormattedTextFormatsRemainingDistanceAcrossLocales() {
        let remaining = MaintenanceDueRemainingText(
            localizationKey: "maintenance.due.remaining_distance",
            kilometers: 1_500,
            days: nil
        )

        let ja = IOSMaintenanceDueRemainingLabel.formattedText(for: remaining, locale: jaLocale)
        let en = IOSMaintenanceDueRemainingLabel.formattedText(for: remaining, locale: enLocale)
        let es = IOSMaintenanceDueRemainingLabel.formattedText(for: remaining, locale: esLocale)

        XCTAssertEqual(Set([ja, en, es]).count, 3)
        XCTAssertTrue(ja.hasPrefix("あと") && ja.contains("1,500") && ja.contains("km"), ja)
        XCTAssertTrue(en.hasSuffix("left") && en.contains("1,500") && en.contains("km"), en)
        XCTAssertTrue(es.hasPrefix("Faltan ") && es.contains("1500") && es.contains("km"), es)
        XCTAssertFalse(ja.contains("%") || en.contains("%") || es.contains("%"))
    }

    /// 超過距離（km）と 0 km・小数丸めの境界値が、各言語の書式で正しく整形されます。
    ///
    /// 責務: `maintenance.due.overdue_distance` に対して 0 km 境界および小数切り捨て/丸め整数表記が追従することを確認します。
    func testFormattedTextFormatsOverdueDistanceAndRoundingBoundaries() {
        let zeroOverdue = MaintenanceDueRemainingText(
            localizationKey: "maintenance.due.overdue_distance",
            kilometers: 0,
            days: nil
        )
        let jaZero = IOSMaintenanceDueRemainingLabel.formattedText(for: zeroOverdue, locale: jaLocale)
        let enZero = IOSMaintenanceDueRemainingLabel.formattedText(for: zeroOverdue, locale: enLocale)
        let esZero = IOSMaintenanceDueRemainingLabel.formattedText(for: zeroOverdue, locale: esLocale)

        XCTAssertEqual(Set([jaZero, enZero, esZero]).count, 3)
        XCTAssertTrue(jaZero.contains("0") && jaZero.hasSuffix("超過"), jaZero)
        XCTAssertTrue(enZero.contains("0") && enZero.hasSuffix("overdue"), enZero)
        XCTAssertTrue(esZero.contains("0") && esZero.hasSuffix("de retraso"), esZero)

        let fractional = MaintenanceDueRemainingText(
            localizationKey: "maintenance.due.overdue_distance",
            kilometers: 250.6,
            days: nil
        )
        let enFractional = IOSMaintenanceDueRemainingLabel.formattedText(for: fractional, locale: enLocale)
        XCTAssertTrue(enFractional.contains("251"), enFractional)
        XCTAssertFalse(enFractional.contains(".6"), enFractional)
    }

    /// 残り日数・超過日数の文言が `ja` / `en` / `es` の言語切替に追従します。
    ///
    /// 責務: `kilometers == nil` の場合に `days` を使って残り・超過の文言が 3 言語で正しく整形されることを確認します。
    func testFormattedTextFormatsRemainingAndOverdueDaysAcrossLocales() {
        let remainingDays = MaintenanceDueRemainingText(
            localizationKey: "maintenance.due.remaining_days",
            kilometers: nil,
            days: 14
        )
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: remainingDays, locale: jaLocale), "あと14日")
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: remainingDays, locale: enLocale), "14 days left")
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: remainingDays, locale: esLocale), "Faltan 14 días")

        let overdueDays = MaintenanceDueRemainingText(
            localizationKey: "maintenance.due.overdue_days",
            kilometers: nil,
            days: 7
        )
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: overdueDays, locale: jaLocale), "7日超過")
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: overdueDays, locale: enLocale), "7 days overdue")
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: overdueDays, locale: esLocale), "7 días de retraso")
    }

    /// 距離と日数の両方が存在するときは距離が優先され、両方 `nil` のときは日数 0 にフォールバックします。
    ///
    /// 責務: `kilometers` 優先分岐および `remaining.days ?? 0` のフォールバック境界が想定通り機能することを確認します。
    func testFormattedTextPrefersKilometersAndFallsBackToZeroDays() {
        let bothPresent = MaintenanceDueRemainingText(
            localizationKey: "maintenance.due.remaining_distance",
            kilometers: 500,
            days: 99
        )
        let enDistance = IOSMaintenanceDueRemainingLabel.formattedText(for: bothPresent, locale: enLocale)
        XCTAssertTrue(enDistance.contains("500") && enDistance.contains("km"), enDistance)
        XCTAssertFalse(enDistance.contains("99"), enDistance)

        let bothNil = MaintenanceDueRemainingText(
            localizationKey: "maintenance.due.overdue_days",
            kilometers: nil,
            days: nil
        )
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: bothNil, locale: jaLocale), "0日超過")
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: bothNil, locale: enLocale), "0 days overdue")
        XCTAssertEqual(IOSMaintenanceDueRemainingLabel.formattedText(for: bothNil, locale: esLocale), "0 días de retraso")
    }
}
#endif
