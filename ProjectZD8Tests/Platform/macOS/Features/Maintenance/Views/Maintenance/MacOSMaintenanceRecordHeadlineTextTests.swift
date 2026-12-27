#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `MacOSMaintenanceRecordHeadlineText` の見出し生成とロケール追従を検証します。
final class MacOSMaintenanceRecordHeadlineTextTests: XCTestCase {
    /// 損傷の種類と複数場所を含む見出しが `ja` / `en` / `es` で切替わることを検証します。
    ///
    /// 責務: 種類・場所の文言解決および `ListFormatter` の区切りが指定ロケールへ追従することを確認します。
    func testDamageTitleChangesAcrossLocalesWithKindAndMultipleLocations() {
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
                "maintenance.damage.location.roof"
            ]
        )

        let jaText = MacOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: Locale(identifier: "ja"))
        let enText = MacOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: Locale(identifier: "en"))
        let esText = MacOSMaintenanceRecordHeadlineText.damageTitle(parts, locale: Locale(identifier: "es"))

        XCTAssertNotEqual(jaText, enText)
        XCTAssertNotEqual(enText, esText)
        XCTAssertNotEqual(jaText, esText)

        XCTAssertTrue(jaText.hasPrefix("擦り傷 "), jaText)
        XCTAssertTrue(jaText.contains("ボンネット") && jaText.contains("フロントバンパー") && jaText.contains("ルーフ"), jaText)
        XCTAssertTrue(jaText.contains("、"), jaText)

        XCTAssertTrue(enText.hasPrefix("Scratch "), enText)
        XCTAssertTrue(enText.contains("Hood") && enText.contains("Front bumper") && enText.contains("Roof"), enText)
        XCTAssertTrue(enText.contains("and"), enText)

        XCTAssertTrue(esText.hasPrefix("Arañazo "), esText)
        XCTAssertTrue(esText.contains("Capó") && esText.contains("Parachoques delantero") && esText.contains("Techo"), esText)
        XCTAssertTrue(esText.contains("y"), esText)
    }

    /// 損傷の種類のみ・場所のみ・要素空の境界ケースを検証します。
    ///
    /// 責務: 片側欠損時に余分な空白が入らず、両方空のとき空文字を返すことを確認します。
    func testDamageTitleHandlesKindOnlyAndLocationsOnlyAndEmpty() {
        let kindOnly = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 0,
            damageKindLocalizationKey: "maintenance.damage.kind.scratch",
            damageLocationLocalizationKeys: []
        )
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.damageTitle(kindOnly, locale: Locale(identifier: "ja")), "擦り傷")
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.damageTitle(kindOnly, locale: Locale(identifier: "en")), "Scratch")
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.damageTitle(kindOnly, locale: Locale(identifier: "es")), "Arañazo")

        let locationsOnly = MaintenanceRecordHeadline(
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
        let jaLoc = MacOSMaintenanceRecordHeadlineText.damageTitle(locationsOnly, locale: Locale(identifier: "ja"))
        let enLoc = MacOSMaintenanceRecordHeadlineText.damageTitle(locationsOnly, locale: Locale(identifier: "en"))
        let esLoc = MacOSMaintenanceRecordHeadlineText.damageTitle(locationsOnly, locale: Locale(identifier: "es"))

        XCTAssertFalse(jaLoc.hasPrefix(" ") || jaLoc.hasSuffix(" "), jaLoc)
        XCTAssertTrue(jaLoc.contains("ボンネット") && jaLoc.contains("フロントバンパー"), jaLoc)
        XCTAssertTrue(enLoc.contains("Hood") && enLoc.contains("Front bumper") && enLoc.contains("and"), enLoc)
        XCTAssertTrue(esLoc.contains("Capó") && esLoc.contains("Parachoques delantero") && esLoc.contains("y"), esLoc)
        XCTAssertNotEqual(jaLoc, enLoc)
        XCTAssertNotEqual(enLoc, esLoc)

        let empty = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 0
        )
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.damageTitle(empty, locale: Locale(identifier: "ja")), "")
    }

    /// 部品・作業の型・追加件数を含む自動見出しが `ja` / `en` / `es` で切替わることを検証します。
    ///
    /// 責務: `partLocalizationKey` が手入力部品名より優先され、`maintenance.headline.more` に件数が埋め込まれることを確認します。
    func testComposedTextChangesAcrossLocalesWithPartWorkTypeAndAdditionalItems() {
        let parts = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: "maintenance.part.free",
            customPartName: "Ignored Custom Part",
            workTypeLocalizationKey: "maintenance.work_type.inspection",
            additionalItemCount: 2
        )

        let jaText = MacOSMaintenanceRecordHeadlineText.composedText(parts, locale: Locale(identifier: "ja"))
        let enText = MacOSMaintenanceRecordHeadlineText.composedText(parts, locale: Locale(identifier: "en"))
        let esText = MacOSMaintenanceRecordHeadlineText.composedText(parts, locale: Locale(identifier: "es"))

        XCTAssertEqual(jaText, "自由記録 点検・調整 ほか2件")
        XCTAssertEqual(enText, "Free entry Inspection / adjustment +2 more")
        XCTAssertEqual(esText, "Entrada libre Inspección / ajuste y 2 más")

        for text in [jaText, enText, esText] {
            XCTAssertFalse(text.contains("%"), text)
            XCTAssertFalse(text.contains("Ignored Custom Part"), text)
        }
    }

    /// 手入力部品名を使用し、追加件数 0 のときは残り件数文言を付けないことを検証します。
    ///
    /// 責務: `partLocalizationKey == nil` で `customPartName` が保持され、`additionalItemCount == 0` が省略されることを確認します。
    func testComposedTextUsesCustomPartNameAndOmitsZeroAdditionalCount() {
        let parts = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: "Custom Oil Filter",
            workTypeLocalizationKey: "maintenance.work_type.inspection",
            additionalItemCount: 0
        )

        XCTAssertEqual(
            MacOSMaintenanceRecordHeadlineText.composedText(parts, locale: Locale(identifier: "ja")),
            "Custom Oil Filter 点検・調整"
        )
        XCTAssertEqual(
            MacOSMaintenanceRecordHeadlineText.composedText(parts, locale: Locale(identifier: "en")),
            "Custom Oil Filter Inspection / adjustment"
        )
        XCTAssertEqual(
            MacOSMaintenanceRecordHeadlineText.composedText(parts, locale: Locale(identifier: "es")),
            "Custom Oil Filter Inspección / ajuste"
        )
    }

    /// 追加件数のみの明細と空明細の境界ケースを検証します。
    ///
    /// 責務: 部品・作業の型が `nil` の場合でも件数文言のみ整形され、すべて空のとき空文字を返すことを確認します。
    func testComposedTextHandlesAdditionalCountOnlyAndEmptyFields() {
        let countOnly = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 1
        )
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.composedText(countOnly, locale: Locale(identifier: "ja")), "ほか1件")
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.composedText(countOnly, locale: Locale(identifier: "en")), "+1 more")
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.composedText(countOnly, locale: Locale(identifier: "es")), "y 1 más")

        let empty = MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: nil,
            customPartName: nil,
            workTypeLocalizationKey: nil,
            additionalItemCount: 0
        )
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.composedText(empty, locale: Locale(identifier: "ja")), "")
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.composedText(empty, locale: Locale(identifier: "en")), "")
        XCTAssertEqual(MacOSMaintenanceRecordHeadlineText.composedText(empty, locale: Locale(identifier: "es")), "")
    }
}
#endif
