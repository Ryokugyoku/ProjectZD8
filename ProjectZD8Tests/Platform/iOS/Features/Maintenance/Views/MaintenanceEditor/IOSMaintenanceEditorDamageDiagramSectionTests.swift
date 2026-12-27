#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for:locale:)` のロケール追従と一覧整形を検証します。
@MainActor
final class IOSMaintenanceEditorDamageDiagramSectionTests: XCTestCase {
    /// 損傷場所が空のときはロケールに応じた案内文言を返します。
    ///
    /// 責務: 空配列で `maintenance.damage.diagram.hint` が `ja` / `en` / `es` ごとに翻訳されて返ることを確認します。
    func testSelectedLocationNamesWithEmptyLocationsReturnsLocalizedHint() {
        let ja = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: [], locale: Locale(identifier: "ja"))
        let en = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: [], locale: Locale(identifier: "en"))
        let es = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: [], locale: Locale(identifier: "es"))

        XCTAssertEqual(ja, "図をタップして傷の場所を選びます")
        XCTAssertEqual(en, "Tap the diagram to select where the damage is")
        XCTAssertEqual(es, "Toque el diagrama para elegir dónde está el daño")
        XCTAssertEqual(Set([ja, en, es]).count, 3)
    }

    /// 損傷場所が1件のときはロケールに応じた場所名のみを返します。
    ///
    /// 責務: `[.frontBumper]` に対して `ja` / `en` / `es` ごとに異なる場所名が出力され、案内文言にならないことを確認します。
    func testSelectedLocationNamesWithSingleLocationTranslatesByLocale() {
        let locations: [MaintenanceDamageLocation] = [.frontBumper]

        let ja = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: locations, locale: Locale(identifier: "ja"))
        let en = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: locations, locale: Locale(identifier: "en"))
        let es = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: locations, locale: Locale(identifier: "es"))

        XCTAssertEqual(ja, "フロントバンパー")
        XCTAssertEqual(en, "Front bumper")
        XCTAssertEqual(es, "Parachoques delantero")
        XCTAssertEqual(Set([ja, en, es]).count, 3)
    }

    /// 損傷場所が複数件のときは `ListFormatter` の結合書式も含めてロケールへ追従します。
    ///
    /// 責務: 2件および3件の損傷場所で、各言語の場所名と接続表記が `ja` / `en` / `es` ごとに切り替わることを確認します。
    func testSelectedLocationNamesWithMultipleLocationsUsesLocaleListFormatting() {
        let twoLocations: [MaintenanceDamageLocation] = [.frontBumper, .hood]

        let jaTwo = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: twoLocations, locale: Locale(identifier: "ja"))
        let enTwo = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: twoLocations, locale: Locale(identifier: "en"))
        let esTwo = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: twoLocations, locale: Locale(identifier: "es"))

        XCTAssertTrue(jaTwo.contains("フロントバンパー") && jaTwo.contains("ボンネット"), jaTwo)
        XCTAssertTrue(jaTwo.contains("、"), jaTwo)
        XCTAssertTrue(enTwo.contains("Front bumper") && enTwo.contains("Hood"), enTwo)
        XCTAssertTrue(enTwo.contains(" and "), enTwo)
        XCTAssertTrue(esTwo.contains("Parachoques delantero") && esTwo.contains("Capó"), esTwo)
        XCTAssertTrue(esTwo.contains(" y "), esTwo)
        XCTAssertEqual(Set([jaTwo, enTwo, esTwo]).count, 3)

        let threeLocations: [MaintenanceDamageLocation] = [.frontBumper, .hood, .leftFrontDoor]
        let jaThree = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: threeLocations, locale: Locale(identifier: "ja"))
        let enThree = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: threeLocations, locale: Locale(identifier: "en"))
        let esThree = IOSMaintenanceEditorDamageDiagramSection.selectedLocationNames(for: threeLocations, locale: Locale(identifier: "es"))

        XCTAssertTrue(jaThree.contains("左前ドア"), jaThree)
        XCTAssertTrue(enThree.contains("Left front door"), enThree)
        XCTAssertTrue(esThree.contains("Puerta delantera izquierda"), esThree)
        XCTAssertNotEqual(jaThree, "図をタップして傷の場所を選びます")
        XCTAssertEqual(Set([jaThree, enThree, esThree]).count, 3)
    }
}
#endif
