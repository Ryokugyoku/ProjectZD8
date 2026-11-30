import XCTest
@testable import ProjectZD8

/// 小さなカタログを組み立てて、検索と順序の規則を検証します。
final class MaintenanceCatalogTests: XCTestCase {
    /// `allParts` は領域・部位・部品のツリー順(定義順)に並びます。
    ///
    /// 責務: 2領域・3部位の部品が深さ優先の定義順で平坦化されることを確認します。
    func testAllPartsFollowTreeOrder() {
        let catalog = makeCatalog()

        XCTAssertEqual(catalog.allParts.map(\.id.rawValue), ["a.s1.p1", "a.s1.p2", "a.s2.p3", "b.s3.p4"])
    }

    /// 部品を持たない領域や部位は `allParts` に影響しません。
    ///
    /// 責務: 空のカタログと空の部位の扱いを確認します。
    func testAllPartsIsEmptyWhenNoParts() {
        XCTAssertEqual(MaintenanceCatalog(areas: [], workTypeFields: [:]).allParts, [])
        let emptySection = MaintenanceCatalogSection(id: "s", localizationKey: "s", parts: [])
        let area = MaintenanceCatalogArea(id: "a", localizationKey: "a", sections: [emptySection])
        XCTAssertEqual(MaintenanceCatalog(areas: [area], workTypeFields: [:]).allParts, [])
    }

    /// 登録済みの部品IDで部品を引けます。
    ///
    /// 責務: ツリーの深い位置にある部品も `part(for:)` で一致することを確認します。
    func testPartForKnownIDReturnsMatchingPart() {
        let catalog = makeCatalog()

        XCTAssertEqual(catalog.part(for: MaintenanceCatalogPartID(rawValue: "b.s3.p4"))?.id.rawValue, "b.s3.p4")
        XCTAssertEqual(catalog.part(for: MaintenanceCatalogPartID(rawValue: "a.s1.p1"))?.localizationKey, "key.p1")
    }

    /// 未登録の部品IDは `nil` です。
    ///
    /// 責務: 一致しないIDと空のIDが `nil` を返すことを確認します。
    func testPartForUnknownIDReturnsNil() {
        let catalog = makeCatalog()

        XCTAssertNil(catalog.part(for: MaintenanceCatalogPartID(rawValue: "a.s1.missing")))
        XCTAssertNil(catalog.part(for: MaintenanceCatalogPartID(rawValue: "")))
    }

    /// 作業の型に登録された共通項目を返します。
    ///
    /// 責務: 登録のある型は登録順の項目を、登録のない型は空配列を返すことを確認します。
    func testWorkTypeFieldsReturnsRegisteredOrEmpty() {
        let catalog = makeCatalog()

        XCTAssertEqual(catalog.workTypeFields(for: .partReplacement).map(\.id.rawValue), ["reason", "source"])
        XCTAssertTrue(catalog.workTypeFields(for: .inspection).isEmpty)
    }

    /// `commonFields` を渡さない場合は空です。
    ///
    /// 責務: イニシャライザの既定値が空配列であることを確認します。
    func testCommonFieldsDefaultsToEmpty() {
        XCTAssertEqual(MaintenanceCatalog(areas: []).commonFields, [])
        XCTAssertEqual(makeCatalog().commonFields, [])
    }

    /// 渡した `commonFields` は順序も含めて保たれます。
    ///
    /// 責務: 初期化時に渡した共通項目がそのまま読めることを確認します。
    func testCommonFieldsPreservesGivenValues() {
        let fields = [
            MaintenanceFieldDefinition(id: MaintenanceFieldID(rawValue: "maker"), localizationKey: "maker", kind: .text, isRequired: false),
            MaintenanceFieldDefinition(id: MaintenanceFieldID(rawValue: "qty"), localizationKey: "qty", kind: .number(unitSymbol: "L"), isRequired: true)
        ]

        let catalog = MaintenanceCatalog(areas: [], commonFields: fields)

        XCTAssertEqual(catalog.commonFields, fields)
        XCTAssertEqual(catalog.commonFields.map(\.id.rawValue), ["maker", "qty"])
    }

    /// 部品の定義を作ります。
    ///
    /// 責務: ID と文言キーだけが異なる部品を返します。
    private func makePart(_ id: String) -> MaintenanceCatalogPart {
        MaintenanceCatalogPart(
            id: MaintenanceCatalogPartID(rawValue: id),
            localizationKey: "key.\(id.split(separator: ".").last!)",
            workTypes: [.periodicReplacement],
            fields: [],
            defaultInterval: nil
        )
    }

    /// 検証用の小さなカタログを作ります。
    ///
    /// 責務: 2領域・3部位・4部品と、部品交換の共通項目2件を持つカタログを返します。
    private func makeCatalog() -> MaintenanceCatalog {
        let areaA = MaintenanceCatalogArea(id: "a", localizationKey: "a", sections: [
            MaintenanceCatalogSection(id: "s1", localizationKey: "s1", parts: [makePart("a.s1.p1"), makePart("a.s1.p2")]),
            MaintenanceCatalogSection(id: "s2", localizationKey: "s2", parts: [makePart("a.s2.p3")])
        ])
        let areaB = MaintenanceCatalogArea(id: "b", localizationKey: "b", sections: [
            MaintenanceCatalogSection(id: "s3", localizationKey: "s3", parts: [makePart("b.s3.p4")])
        ])
        let fields = [
            MaintenanceFieldDefinition(id: MaintenanceFieldID(rawValue: "reason"), localizationKey: "reason", kind: .text, isRequired: true),
            MaintenanceFieldDefinition(id: MaintenanceFieldID(rawValue: "source"), localizationKey: "source", kind: .flag, isRequired: false)
        ]
        return MaintenanceCatalog(areas: [areaA, areaB], workTypeFields: [.partReplacement: fields])
    }
}
