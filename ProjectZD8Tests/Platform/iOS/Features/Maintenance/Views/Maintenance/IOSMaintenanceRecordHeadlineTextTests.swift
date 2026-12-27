#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `IOSMaintenanceRecordHeadlineText` のロケール追従見出し整形ロジックを検証します。
final class IOSMaintenanceRecordHeadlineTextTests: XCTestCase {
    private let jaLocale = Locale(identifier: "ja")
    private let enLocale = Locale(identifier: "en")
    private let esLocale = Locale(identifier: "es")

    /// 種類と複数の場所を持つ損傷見出しが、`ja` / `en` / `es` の各言語とリスト区切りに追従します。
    ///
    /// 責務: 種類・場所の翻訳文言と `ListFormatter` の区切り記号が 3 言語で実際に切り替わることを確認します。
    func testDamageTitleFormatsKindAndMultipleLocationsAcrossLocales() {
        let parts = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 0,
            damageKindLocalizationKey: "maintenance.damage.kind.scratch",
            damageLocationLocalizationKeys: [
                "maintenance.damage.location.hood",
                "maintenance.damage.location.front_bumper",
                "maintenance.damage.location.left_front_door"
            ]
        )

        let ja = IOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: jaLocale)
        let en = IOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: enLocale)
        let es = IOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: esLocale)

        XCTAssertEqual(Set([ja, en, es]).count, 3)
        XCTAssertTrue(ja.hasPrefix("擦り傷 "), ja)
        XCTAssertTrue(ja.contains("ボンネット") && ja.contains("、"), ja)
        XCTAssertTrue(en.hasPrefix("Scratch "), en)
        XCTAssertTrue(en.contains("Hood") && en.contains(" and "), en)
        XCTAssertTrue(es.hasPrefix("Arañazo "), es)
        XCTAssertTrue(es.contains("Capó") && es.contains(" y "), es)
        XCTAssertFalse(ja.contains("maintenance.damage.") || en.contains("maintenance.damage.") || es.contains("maintenance.damage."))
    }

    /// 損傷の種類のみ指定された場合、余分な空白や区切りを付けずに種類名だけを返します。
    ///
    /// 責務: `damageLocationLocalizationKeys` が空の境界条件で、各言語の種類名のみが出力されることを確認します。
    func testDamageTitleWithKindOnlyOmitsTrailingSeparator() {
        let parts = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 0,
            damageKindLocalizationKey: "maintenance.damage.kind.dent",
            damageLocationLocalizationKeys: []
        )

        let ja = IOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: jaLocale)
        let en = IOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: enLocale)
        let es = IOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: esLocale)

        XCTAssertEqual(ja, "へこみ")
        XCTAssertEqual(en, "Dent")
        XCTAssertEqual(es, "Abolladura")
    }

    /// 種類が未選択で場所のみ 1 件または複数件ある場合、先頭空白なしで場所文字列を返します。
    ///
    /// 責務: `damageKindLocalizationKey` が `nil` の場合に場所（1 件・2 件）の連結結果が各言語へ追従することを確認します。
    func testDamageTitleWithLocationsOnlyOmitsLeadingSpace() {
        let singleLocation = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 0,
            damageKindLocalizationKey: nil,
            damageLocationLocalizationKeys: ["maintenance.damage.location.hood"]
        )
        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.damageTitle(singleLocation, locale: jaLocale), "ボンネット")
        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.damageTitle(singleLocation, locale: enLocale), "Hood")
        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.damageTitle(singleLocation, locale: esLocale), "Capó")

        let twoLocations = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 0,
            damageKindLocalizationKey: nil,
            damageLocationLocalizationKeys: [
                "maintenance.damage.location.hood",
                "maintenance.damage.location.front_bumper"
            ]
        )
        let jaTwo = IOSMaintenanceRecordHeadlineText.damageTitle(twoLocations, locale: jaLocale)
        let enTwo = IOSMaintenanceRecordHeadlineText.damageTitle(twoLocations, locale: enLocale)
        let esTwo = IOSMaintenanceRecordHeadlineText.damageTitle(twoLocations, locale: esLocale)
        XCTAssertEqual(Set([jaTwo, enTwo, esTwo]).count, 3)
        XCTAssertFalse(jaTwo.hasPrefix(" ") || enTwo.hasPrefix(" ") || esTwo.hasPrefix(" "))
    }

    /// 損傷の種類も場所も空の場合、`damageTitle` は空文字列を返します。
    ///
    /// 責務: 損傷要素がすべて欠落した境界入力でクラッシュや余分な空白出力が起きないことを確認します。
    func testDamageTitleReturnsEmptyStringWhenKindAndLocationsAreEmpty() {
        let empty = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 0,
            damageKindLocalizationKey: nil,
            damageLocationLocalizationKeys: []
        )

        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.damageTitle(empty, locale: jaLocale), "")
        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.damageTitle(empty, locale: enLocale), "")
        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.damageTitle(empty, locale: esLocale), "")
    }

    /// 追加明細件数文言が `ja` / `en` / `es` の各言語と書式に追従し、書式指定子を残しません。
    ///
    /// 責務: `additionalItemsText` が 1 件・複数件・0 件境界でロケールごとの文字列を正しく生成することを確認します。
    func testAdditionalItemsTextFormatsCountAcrossLocalesAndBoundaries() {
        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.additionalItemsText(count: 3, locale: jaLocale), "ほか3件")
        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.additionalItemsText(count: 3, locale: enLocale), "+3 more")
        XCTAssertEqual(IOSMaintenanceRecordHeadlineText.additionalItemsText(count: 3, locale: esLocale), "y 3 más")

        for count in [0, 1, 1_200] {
            let ja = IOSMaintenanceRecordHeadlineText.additionalItemsText(count: count, locale: jaLocale)
            let en = IOSMaintenanceRecordHeadlineText.additionalItemsText(count: count, locale: enLocale)
            let es = IOSMaintenanceRecordHeadlineText.additionalItemsText(count: count, locale: esLocale)

            XCTAssertEqual(Set([ja, en, es]).count, 3, "count=\(count)")
            XCTAssertFalse(ja.contains("%") || en.contains("%") || es.contains("%"), "count=\(count)")
            XCTAssertFalse(ja.contains("maintenance.headline.more"), ja)
        }
    }
}
#endif
