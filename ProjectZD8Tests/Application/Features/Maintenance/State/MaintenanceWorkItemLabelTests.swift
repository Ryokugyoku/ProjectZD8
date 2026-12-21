import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceWorkItemLabel` の表示キーと選べる作業の型を検証します。
final class MaintenanceWorkItemLabelTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func catalog(workTypes: [MaintenanceWorkType]) -> MaintenanceCatalog {
        let part = MaintenanceCatalogPart(
            id: F.oil, localizationKey: "part.oil", workTypes: workTypes, fields: [], defaultInterval: nil
        )
        let section = MaintenanceCatalogSection(id: "s", localizationKey: "s", parts: [part])
        return MaintenanceCatalog(areas: [MaintenanceCatalogArea(id: "a", localizationKey: "a", sections: [section])])
    }

    /// 部品ありの明細は部品のキーと、部品の作業の型を返します。
    func testItemWithCatalogPart() {
        let item = MaintenanceWorkItem(workType: .inspection, partID: F.oil)

        let label = MaintenanceWorkItemLabel.make(item: item, catalog: catalog(workTypes: [.inspection, .overhaul]))

        XCTAssertEqual(label.partLocalizationKey, "part.oil")
        XCTAssertEqual(label.availableWorkTypes, [.inspection, .overhaul])
        XCTAssertEqual(label.workTypeLocalizationKey, "maintenance.work_type.inspection")
    }

    /// 部品なしの明細は全作業の型を選べ、自由記録の部品名を持ちます。
    func testFreeformItemOffersAllWorkTypes() {
        let item = MaintenanceWorkItem(workType: .overhaul, customPartName: "自作品")

        let label = MaintenanceWorkItemLabel.make(item: item, catalog: catalog(workTypes: [.inspection]))

        XCTAssertNil(label.partLocalizationKey)
        XCTAssertEqual(label.customPartName, "自作品")
        XCTAssertEqual(label.availableWorkTypes, MaintenanceWorkType.allCases)
    }

    /// カタログにない部品は全作業の型を選べ、部品キーは nil です。
    func testUnknownPartFallsBackToAllWorkTypes() {
        let item = MaintenanceWorkItem(workType: .inspection, partID: F.tires)

        let label = MaintenanceWorkItemLabel.make(item: item, catalog: catalog(workTypes: [.inspection]))

        XCTAssertNil(label.partLocalizationKey)
        XCTAssertEqual(label.availableWorkTypes, MaintenanceWorkType.allCases)
    }

    /// 作業の型のキーは `maintenance.work_type.<snake_case>` です。
    func testWorkTypeKeys() {
        let expected: [MaintenanceWorkType: String] = [
            .periodicReplacement: "periodic_replacement", .inspection: "inspection",
            .partReplacement: "part_replacement", .unitSwap: "unit_swap",
            .overhaul: "overhaul", .installation: "installation", .troubleshooting: "troubleshooting"
        ]
        XCTAssertEqual(expected.count, MaintenanceWorkType.allCases.count)
        for (type, suffix) in expected {
            let label = MaintenanceWorkItemLabel.make(item: MaintenanceWorkItem(workType: type), catalog: catalog(workTypes: []))
            XCTAssertEqual(label.workTypeLocalizationKey, "maintenance.work_type.\(suffix)")
        }
    }
}
