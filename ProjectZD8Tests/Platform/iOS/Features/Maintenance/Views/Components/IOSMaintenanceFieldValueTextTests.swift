#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `IOSMaintenanceFieldValueText.formattedChoices(keys:locale:)` のロケール追従と結合規則を検証します。
@MainActor
final class IOSMaintenanceFieldValueTextTests: XCTestCase {
    /// 検証対象の言語ロケール一覧です。
    private let locales: [(code: String, locale: Locale)] = [
        ("ja", Locale(identifier: "ja")),
        ("en", Locale(identifier: "en")),
        ("es", Locale(identifier: "es"))
    ]

    /// 空配列では全ロケールで空文字を返します。
    ///
    /// 責務: 選択肢キーが空の場合、`ja` / `en` / `es` いずれでも `""` になることを確認します。
    func testFormattedChoicesWithEmptyKeysReturnsEmptyString() {
        for entry in locales {
            let result = IOSMaintenanceFieldValueText.formattedChoices(keys: [], locale: entry.locale)
            XCTAssertEqual(result, "", "空配列は空文字であるべき (\(entry.code))")
        }
    }

    /// 1件の選択肢キーではセパレータなしでロケールに応じた翻訳文言を返します。
    ///
    /// 責務: `ja` / `en` / `es` の切替により翻訳文字列が実際に変化し、`" / "` が付かないことを確認します。
    func testFormattedChoicesWithSingleKeyTranslatesByLocaleWithoutSeparator() {
        let keys = ["maintenance.catalog.option.front_rear.front"]

        let ja = IOSMaintenanceFieldValueText.formattedChoices(keys: keys, locale: Locale(identifier: "ja"))
        let en = IOSMaintenanceFieldValueText.formattedChoices(keys: keys, locale: Locale(identifier: "en"))
        let es = IOSMaintenanceFieldValueText.formattedChoices(keys: keys, locale: Locale(identifier: "es"))

        XCTAssertEqual(ja, "前")
        XCTAssertEqual(en, "Front")
        XCTAssertEqual(es, "Delantero")
        XCTAssertEqual(Set([ja, en, es]).count, 3)
        XCTAssertFalse(ja.contains(" / "))
        XCTAssertFalse(en.contains(" / "))
        XCTAssertFalse(es.contains(" / "))
    }

    /// 複数の選択肢キーでは各要素をロケール翻訳したうえでスラッシュ区切りで結合します。
    ///
    /// 責務: 2件および3件のキー配列で `ja` / `en` / `es` ごとに翻訳・順序・`" / "` 区切りが保たれることを確認します。
    func testFormattedChoicesWithMultipleKeysJoinsTranslatedValuesBySlash() {
        let twoKeys = [
            "maintenance.catalog.option.front_rear.front",
            "maintenance.catalog.option.front_rear.rear"
        ]

        let jaTwo = IOSMaintenanceFieldValueText.formattedChoices(keys: twoKeys, locale: Locale(identifier: "ja"))
        let enTwo = IOSMaintenanceFieldValueText.formattedChoices(keys: twoKeys, locale: Locale(identifier: "en"))
        let esTwo = IOSMaintenanceFieldValueText.formattedChoices(keys: twoKeys, locale: Locale(identifier: "es"))

        XCTAssertEqual(jaTwo, "前 / 後")
        XCTAssertEqual(enTwo, "Front / Rear")
        XCTAssertEqual(esTwo, "Delantero / Trasero")
        XCTAssertEqual(Set([jaTwo, enTwo, esTwo]).count, 3)

        let threeKeys = twoKeys + ["maintenance.catalog.option.inspection_verdict.caution"]
        let jaThree = IOSMaintenanceFieldValueText.formattedChoices(keys: threeKeys, locale: Locale(identifier: "ja"))
        let enThree = IOSMaintenanceFieldValueText.formattedChoices(keys: threeKeys, locale: Locale(identifier: "en"))
        let esThree = IOSMaintenanceFieldValueText.formattedChoices(keys: threeKeys, locale: Locale(identifier: "es"))

        XCTAssertEqual(jaThree, "前 / 後 / 要注意")
        XCTAssertEqual(enThree, "Front / Rear / Caution")
        XCTAssertEqual(esThree, "Delantero / Trasero / Precaución")
    }

    /// 未登録キーが含まれても空にならずフォールバック文字列を保ちます。
    ///
    /// 責務: カタログに存在しないキーでもクラッシュせずキー文字列でフォールバック結合されることを確認します。
    func testFormattedChoicesWithUnknownKeyFallsBackToKeyString() {
        let keys = ["maintenance.test.unknown_choice_key", "maintenance.catalog.option.front_rear.front"]
        let result = IOSMaintenanceFieldValueText.formattedChoices(keys: keys, locale: Locale(identifier: "en"))
        XCTAssertEqual(result, "maintenance.test.unknown_choice_key / Front")
    }
}
#endif
