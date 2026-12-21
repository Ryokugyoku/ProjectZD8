import Foundation
import XCTest
@testable import ZD8Domain
import ZD8DomainTestSupport

/// `MaintenanceRecord` の `Decodable` が旧形式のJSONを新形式として読めることを検証します。
final class MaintenanceRecordLegacyDecodingTests: XCTestCase {
    private typealias Fixtures = MaintenanceLegacyJSONFixtures

    /// `schemaVersion` のない1件の旧記録を、変換規則どおりの新形式として復号します。
    ///
    /// 責務: 手書きの旧JSONから期待する記録を組み立て、完全一致することを確認します。
    func testSingleLegacyRecordDecodesAsMigratedRecord() throws {
        let item = Fixtures.itemJSON(
            component: "engineAssembly",
            operation: "replacement",
            partName: "Engine",
            quantity: 1,
            unit: "pc",
            notes: "swap"
        )
        let json = Fixtures.recordJSON(
            kind: "heavy",
            title: "Engine swap",
            items: [item],
            photos: [Fixtures.photoJSON],
            fastenerGroups: [Fixtures.fastenerGroupJSON],
            odometer: 80_000
        )

        let record = try JSONDecoder().decode(MaintenanceRecord.self, from: Fixtures.data(json))

        let expectedItem = MaintenanceWorkItem(
            id: UUID(uuidString: Fixtures.itemID)!,
            workType: .unitSwap,
            partID: MaintenanceCatalogPartID(rawValue: "engine.assembly.engine"),
            fieldValues: [
                .partName: .text("Engine"),
                .quantity: .number(1),
                .quantityUnit: .text("pc"),
                .legacyComponent: .choice("engineAssembly"),
                .legacyOperation: .choice("replacement")
            ],
            notes: "swap"
        )
        let expected = MaintenanceRecord(
            id: MaintenanceRecordID(rawValue: UUID(uuidString: Fixtures.recordID)!),
            vehicleID: VehicleID(rawValue: UUID(uuidString: Fixtures.vehicleID)!),
            title: "Engine swap",
            isTitleCustomized: true,
            performedAt: Date(timeIntervalSinceReferenceDate: Fixtures.performedAt),
            odometerKilometers: 80_000,
            performer: .selfService,
            totalCost: nil,
            notes: "record notes",
            status: .completed,
            workItems: [expectedItem],
            photos: [Fixtures.expectedPhoto],
            fastenerGroups: [Fixtures.expectedFastenerGroup],
            createdAt: Date(timeIntervalSinceReferenceDate: Fixtures.createdAt),
            updatedAt: Date(timeIntervalSinceReferenceDate: Fixtures.updatedAt),
            deletedAt: nil
        )
        XCTAssertEqual(record, expected)
        XCTAssertEqual(record.kind, .heavy)
    }

    /// CloudKit が保存する形(`[MaintenanceRecord]` のJSON配列)の旧形式を読めます。
    ///
    /// 責務: 旧記録2件の配列が順序どおり新形式の配列として復号されることを確認します。
    func testLegacyRecordArrayDecodes() throws {
        let light = Fixtures.recordJSON(
            kind: "light",
            title: "Oil",
            items: [Fixtures.itemJSON(component: "engineOil", operation: "replacement")]
        )
        let heavy = Fixtures.recordJSON(
            kind: "heavy",
            title: "Brakes",
            items: [Fixtures.itemJSON(component: "brakePads", operation: "replacement")]
        )
        let array = "[\(light), \(heavy)]"

        let records = try JSONDecoder().decode([MaintenanceRecord].self, from: Fixtures.data(array))

        XCTAssertEqual(records.map(\.title), ["Oil", "Brakes"])
        XCTAssertEqual(records.map { $0.workItems.first?.workType }, [.periodicReplacement, .partReplacement])
        XCTAssertEqual(records.map(\.status), [.completed, .completed])
    }

    /// 新形式と旧形式が混在する配列も、旧データを1件も落とさず読めます。
    ///
    /// 責務: 新形式で符号化した記録と旧形式の記録が同じ配列にあっても全件復号できることを確認します。
    func testMixedArrayOfNewAndLegacyRecordsDecodes() throws {
        let newRecord = MaintenanceRecord(vehicleID: VehicleID(), title: "New")
        let newData = try JSONEncoder().encode(newRecord)
        let newJSON = try XCTUnwrap(String(data: newData, encoding: .utf8))
        let legacyJSON = Fixtures.recordJSON(kind: "light", title: "Old")

        let records = try JSONDecoder().decode([MaintenanceRecord].self, from: Fixtures.data("[\(legacyJSON), \(newJSON)]"))

        XCTAssertEqual(records.map(\.title), ["Old", "New"])
        XCTAssertEqual(records.last, newRecord)
    }

    /// 旧形式の1件の記録を `MaintenanceRecord` として復号した結果は、変換器の出力と一致します。
    ///
    /// 責務: 復号経路と `MaintenanceLegacyRecordConverter` の結果が食い違わないことを確認します。
    func testDecodingMatchesConverterOutput() throws {
        let json = Fixtures.recordJSON(
            kind: "light",
            items: [Fixtures.itemJSON(component: "other", operation: "fabrication", partName: "Bracket")]
        )

        let decoded = try JSONDecoder().decode(MaintenanceRecord.self, from: Fixtures.data(json))

        XCTAssertEqual(decoded, try Fixtures.convert(json))
    }
}
