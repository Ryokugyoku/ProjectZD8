import XCTest
@testable import ProjectZD8

/// `MaintenanceFieldValueSummary` が値のある項目だけを並び順どおりに返すことを検証します。
final class MaintenanceFieldValueSummaryTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func id(_ raw: String) -> MaintenanceFieldID { MaintenanceFieldID(rawValue: raw) }

    private func def(_ raw: String, _ kind: MaintenanceFieldKind) -> MaintenanceFieldDefinition {
        MaintenanceFieldDefinition(id: id(raw), localizationKey: "k.\(raw)", kind: kind, isRequired: false)
    }

    private func options(_ ids: [String]) -> [MaintenanceFieldOption] {
        ids.map { MaintenanceFieldOption(id: $0, localizationKey: "opt.\($0)") }
    }

    private func catalog() -> MaintenanceCatalog {
        let part = MaintenanceCatalogPart(
            id: F.oil, localizationKey: "part", workTypes: [.inspection],
            fields: [def("size", .number(unitSymbol: "mm")), def("grade", .choice(options(["a", "b"]))), def("memo", .text)],
            defaultInterval: nil
        )
        let section = MaintenanceCatalogSection(id: "s", localizationKey: "s", parts: [part])
        return MaintenanceCatalog(
            areas: [MaintenanceCatalogArea(id: "a", localizationKey: "a", sections: [section])],
            commonFields: [def("tags", .multiChoice(options(["x", "y", "z"])))],
            workTypeFields: [.inspection: [def("done", .flag)]]
        )
    }

    private func entries(_ values: [String: MaintenanceFieldValue]) -> [MaintenanceFieldValueSummaryEntry] {
        let item = MaintenanceWorkItem(
            workType: .inspection, partID: F.oil,
            fieldValues: Dictionary(uniqueKeysWithValues: values.map { (id($0.key), $0.value) })
        )
        return MaintenanceFieldValueSummary.entries(item: item, catalog: catalog())
    }

    /// 値のない項目は含まれません。値がなければ空です。
    func testOnlyFieldsWithValuesAppear() {
        XCTAssertTrue(entries([:]).isEmpty)
        XCTAssertEqual(entries(["memo": .text("m")]).map(\.fieldID), [id("memo")])
    }

    /// part、workType、common、other の順に並びます。
    func testOrderFollowsGroups() {
        let result = entries([
            "extra": .text("e"), "tags": .choices(["x"]), "done": .flag(true), "size": .number(1)
        ])

        XCTAssertEqual(result.map(\.fieldID.rawValue), ["size", "done", "tags", "extra"])
        XCTAssertEqual(result.map(\.fieldLocalizationKey), ["k.size", "k.done", "k.tags", "maintenance.catalog.field.extra"])
    }

    /// choice は選択肢のキー1件、multiChoice は値の順のキーです。
    func testChoiceOptionKeys() {
        let result = entries(["grade": .choice("b"), "tags": .choices(["z", "x"])])

        XCTAssertEqual(result[0].value, .choice("b"))
        XCTAssertEqual(result[0].optionLocalizationKeys, ["opt.b"])
        XCTAssertEqual(result[1].optionLocalizationKeys, ["opt.z", "opt.x"])
    }

    /// カタログにない選択肢 ID は除かれます。
    func testUnknownOptionIDsAreDropped() {
        let result = entries(["grade": .choice("nope"), "tags": .choices(["y", "ghost"])])

        XCTAssertEqual(result[0].optionLocalizationKeys, [])
        XCTAssertEqual(result[1].optionLocalizationKeys, ["opt.y"])
    }

    /// 単位は number の定義から、選択肢のキーは選択式以外で空です。
    func testUnitSymbolAndNonChoiceEntries() {
        let result = entries(["size": .number(12), "memo": .text("m"), "extra": .number(3)])

        XCTAssertEqual(result.map(\.unitSymbol), ["mm", nil, nil])
        XCTAssertEqual(result.map(\.value), [.number(12), .text("m"), .number(3)])
        XCTAssertTrue(result.allSatisfy { $0.optionLocalizationKeys.isEmpty })
    }
}
