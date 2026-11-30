import XCTest
@testable import ProjectZD8

/// 標準整備カタログの全部品について、項目 ID・選択肢・必須指定の整合を検証します(§4.3)。
final class MaintenanceStandardCatalogFieldIntegrityTests: XCTestCase {
    private let catalog = MaintenanceStandardCatalog.catalog

    /// 項目 ID が部品の項目・共通の項目・作業の型の項目の間で重なりません。
    ///
    /// 責務: 部品ごとに、その部品で使える全項目の ID が一意であることを確認します。
    func testFieldIDsDoNotOverlapAcrossPartCommonAndWorkTypeFields() {
        for part in catalog.allParts {
            let typeFields = part.workTypes.flatMap { catalog.workTypeFields(for: $0) }
            var ids = part.fields.map(\.id.rawValue) + catalog.commonFields.map(\.id.rawValue)
            let typeIDs = Set(typeFields.map(\.id.rawValue))
            ids += Array(typeIDs)
            let duplicates = Dictionary(grouping: ids, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
            XCTAssertEqual(duplicates, [], "\(part.id.rawValue) で項目 ID が重複")
        }
    }

    /// 部品の項目は 0〜4個で、すべて任意です。
    ///
    /// 責務: 部品固有の項目の必須指定と個数(§1.4 の5部品を除く)を確認します。
    func testPartFieldsAreOptionalAndBounded() {
        let detailed: Set<String> = [
            "engine.lubrication.engine_oil", "chassis.wheels.tires", "brakes.friction.brake_pads",
            "electrical.power.battery", "engine.bottom_end.crankshaft"
        ]
        for part in catalog.allParts {
            XCTAssertTrue(part.fields.allSatisfy { !$0.isRequired }, "\(part.id.rawValue) に必須項目")
            if !detailed.contains(part.id.rawValue) {
                XCTAssertLessThanOrEqual(part.fields.count, 4, "\(part.id.rawValue) の項目が5個以上")
            }
        }
    }

    /// 選択式の項目は選択肢が2個以上で、選択肢 ID が重なりません。
    ///
    /// 責務: 部品・共通・作業の型のすべての項目で選択肢の数と一意性を確認します。
    func testChoiceOptionsHaveAtLeastTwoUniqueIDs() {
        let typeFields = MaintenanceWorkType.allCases.flatMap { catalog.workTypeFields(for: $0) }
        let all = catalog.allParts.flatMap { part in part.fields.map { (part.id.rawValue, $0) } }
            + (catalog.commonFields + typeFields).map { ("共通/作業の型", $0) }
        for (owner, field) in all {
            guard let options = field.kind.testOptions else { continue }
            let ids = options.map(\.id)
            XCTAssertGreaterThanOrEqual(ids.count, 2, "\(owner) の \(field.id.rawValue) の選択肢が1個以下")
            XCTAssertEqual(ids.count, Set(ids).count, "\(owner) の \(field.id.rawValue) の選択肢 ID が重複")
        }
    }

    /// 同じ項目 ID を複数の部品で使う場合は同じ定義です。
    ///
    /// 責務: 部品をまたいで同じ ID の項目の定義が一致することを確認します。
    func testSharedFieldIDsHaveIdenticalDefinitions() {
        var known: [String: MaintenanceFieldDefinition] = [:]
        for part in catalog.allParts {
            for field in part.fields {
                if let existing = known[field.id.rawValue] {
                    XCTAssertEqual(existing, field, "\(part.id.rawValue) の \(field.id.rawValue) の定義が他の部品と異なる")
                }
                known[field.id.rawValue] = field
            }
        }
    }

    /// カタログが空でなく、全部品が1つ以上の作業の型を持ちます。
    ///
    /// 責務: 空のカタログで全件検査が素通りしないことと、作業の型が空でないことを確認します。
    func testCatalogIsPopulatedAndEveryPartHasWorkTypes() {
        XCTAssertEqual(catalog.allParts.count, MaintenanceStandardCatalogExpectation.partIDs.count)
        for part in catalog.allParts {
            XCTAssertFalse(part.workTypes.isEmpty, "\(part.id.rawValue) の作業の型が空")
            XCTAssertEqual(Set(part.workTypes).count, part.workTypes.count, "\(part.id.rawValue) の作業の型が重複")
        }
    }
}
