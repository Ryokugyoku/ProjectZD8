import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceWorkItemFieldLayout` のグループの並び・省略・other の作り方を検証します。
final class MaintenanceWorkItemFieldLayoutTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func def(_ id: String, kind: MaintenanceFieldKind = .text) -> MaintenanceFieldDefinition {
        MaintenanceFieldDefinition(id: MaintenanceFieldID(rawValue: id), localizationKey: "k.\(id)", kind: kind, isRequired: true)
    }

    private func catalog(
        partFields: [MaintenanceFieldDefinition] = [],
        workTypeFields: [MaintenanceFieldDefinition] = [],
        commonFields: [MaintenanceFieldDefinition] = []
    ) -> MaintenanceCatalog {
        let part = MaintenanceCatalogPart(
            id: F.oil, localizationKey: "part", workTypes: [.inspection], fields: partFields, defaultInterval: nil
        )
        let section = MaintenanceCatalogSection(id: "s", localizationKey: "s", parts: [part])
        return MaintenanceCatalog(
            areas: [MaintenanceCatalogArea(id: "a", localizationKey: "a", sections: [section])],
            commonFields: commonFields,
            workTypeFields: [.inspection: workTypeFields]
        )
    }

    private func item(_ values: [String: MaintenanceFieldValue] = [:], partID: MaintenanceCatalogPartID? = F.oil) -> MaintenanceWorkItem {
        MaintenanceWorkItem(
            workType: .inspection,
            partID: partID,
            fieldValues: Dictionary(uniqueKeysWithValues: values.map { (MaintenanceFieldID(rawValue: $0.key), $0.value) })
        )
    }

    /// part、workType、common、other の順に並びます。
    ///
    /// 責務: グループの順序を確認します。
    func testGroupOrderIsPartWorkTypeCommonOther() {
        let cat = catalog(partFields: [def("p")], workTypeFields: [def("w")], commonFields: [def("c")])

        let groups = MaintenanceWorkItemFieldLayout.groups(for: item(["extra": .text("x")]), catalog: cat)

        XCTAssertEqual(groups.map(\.kind), [.part, .workType, .common, .other])
        XCTAssertEqual(groups[0].fields.map(\.id.rawValue), ["p"])
        XCTAssertEqual(groups[1].fields.map(\.id.rawValue), ["w"])
        XCTAssertEqual(groups[2].fields.map(\.id.rawValue), ["c"])
        XCTAssertEqual(groups[3].fields.map(\.id.rawValue), ["extra"])
    }

    /// 中身のないグループは返りません。
    ///
    /// 責務: 空グループの省略を確認します。
    func testEmptyGroupsAreOmitted() {
        let cat = catalog(partFields: [def("p")], commonFields: [def("c")])

        let groups = MaintenanceWorkItemFieldLayout.groups(for: item(), catalog: cat)

        XCTAssertEqual(groups.map(\.kind), [.part, .common])
    }

    /// 項目が何もなければ空配列です。
    func testNoFieldsAtAllReturnsEmpty() {
        XCTAssertTrue(MaintenanceWorkItemFieldLayout.groups(for: item(), catalog: catalog()).isEmpty)
    }

    /// 部品なしの明細は part グループを持ちません。
    ///
    /// 責務: 自由記録でも作業の型・共通・other が出ることを確認します。
    func testItemWithoutPartHasNoPartGroup() {
        let cat = catalog(partFields: [def("p")], workTypeFields: [def("w")], commonFields: [def("c")])

        let groups = MaintenanceWorkItemFieldLayout.groups(for: item(["part_name": .text("x")], partID: nil), catalog: cat)

        XCTAssertEqual(groups.map(\.kind), [.workType, .common, .other])
    }

    /// other の定義は値から作られます。
    ///
    /// 責務: id・キー・種類・必須の既定を確認します。
    func testOtherDefinitionsAreBuiltFromValues() throws {
        let values: [String: MaintenanceFieldValue] = [
            "specification": .text("5W-30"), "quantity": .number(4), "flag_x": .flag(true),
            "choice_x": .choice("a"), "multi_x": .choices(["a", "b"])
        ]

        let groups = MaintenanceWorkItemFieldLayout.groups(for: item(values), catalog: catalog())

        let other = try XCTUnwrap(groups.first)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(other.kind, .other)
        XCTAssertEqual(other.fields.map(\.id.rawValue), ["choice_x", "flag_x", "multi_x", "quantity", "specification"])
        for field in other.fields {
            XCTAssertEqual(field.localizationKey, "maintenance.catalog.field.\(field.id.rawValue)")
            XCTAssertFalse(field.isRequired)
        }
        let kinds = Dictionary(uniqueKeysWithValues: other.fields.map { ($0.id.rawValue, $0.kind) })
        XCTAssertEqual(kinds["quantity"], .number(unitSymbol: nil))
        XCTAssertEqual(kinds["specification"], .text)
        XCTAssertEqual(kinds["flag_x"], .text)
        XCTAssertEqual(kinds["choice_x"], .text)
        XCTAssertEqual(kinds["multi_x"], .text)
    }

    /// 旧形式の保持用の項目は other に出ません。
    func testLegacyFieldsAreExcludedFromOther() {
        let values: [String: MaintenanceFieldValue] = ["legacy_component": .text("a"), "legacy_operation": .text("b")]

        XCTAssertTrue(MaintenanceWorkItemFieldLayout.groups(for: item(values), catalog: catalog()).isEmpty)
    }

    /// 前のグループにある id は other に重複して出ません。
    func testIDsInEarlierGroupsAreNotRepeatedInOther() {
        let cat = catalog(partFields: [def("p")], workTypeFields: [def("w")], commonFields: [def("c")])
        let values: [String: MaintenanceFieldValue] = ["p": .text("1"), "w": .text("2"), "c": .text("3"), "z": .text("4")]

        let groups = MaintenanceWorkItemFieldLayout.groups(for: item(values), catalog: cat)

        XCTAssertEqual(groups.map(\.kind), [.part, .workType, .common, .other])
        XCTAssertEqual(groups.last?.fields.map(\.id.rawValue), ["z"])
    }
}
