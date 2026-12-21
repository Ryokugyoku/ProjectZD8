import Foundation
import XCTest
@testable import ZD8Domain
import ZD8DomainTestSupport

/// 旧形式の明細項目と記録の既定値の移し方を検証します。
final class MaintenanceLegacyRecordConverterFieldTests: XCTestCase {
    private typealias Fixtures = MaintenanceLegacyJSONFixtures

    /// 値のある項目は同名の `fieldValues` へ入り、数量は数値、単位は `quantityUnit` になります。
    ///
    /// 責務: 全項目が埋まった明細の `fieldValues`・メモ・既定値を確認します。
    func testFilledFieldsAreMovedIntoFieldValues() throws {
        let item = try convertedItem(Fixtures.itemJSON(
            component: "engineOil",
            operation: "replacement",
            partName: "Oil",
            productName: "Product",
            manufacturer: "Maker",
            specification: "0W-20",
            quantity: 3.5,
            unit: "L",
            notes: "item notes"
        ))

        let expected: [MaintenanceFieldID: MaintenanceFieldValue] = [
            .partName: .text("Oil"),
            .productName: .text("Product"),
            .manufacturer: .text("Maker"),
            .specification: .text("0W-20"),
            .quantity: .number(3.5),
            .quantityUnit: .text("L"),
            .legacyComponent: .choice("engineOil"),
            .legacyOperation: .choice("replacement")
        ]
        XCTAssertEqual(item.fieldValues, expected)
        XCTAssertEqual(item.notes, "item notes")
        XCTAssertEqual(item.id, UUID(uuidString: Fixtures.itemID))
        XCTAssertNil(item.nextDue)
        XCTAssertNil(item.cost)
        XCTAssertEqual(item.photoIDs, [])
    }

    /// 空文字の項目と `nil` の数量は `fieldValues` に入りません。
    ///
    /// 責務: 値のない項目が空の値として残らず、`legacyComponent`/`legacyOperation` だけが残ることを確認します。
    func testEmptyStringsAndNilQuantityAreNotStored() throws {
        let item = try convertedItem(Fixtures.itemJSON(component: "tires", operation: "inspection"))

        let expected: [MaintenanceFieldID: MaintenanceFieldValue] = [
            .legacyComponent: .choice("tires"),
            .legacyOperation: .choice("inspection")
        ]
        XCTAssertEqual(item.fieldValues, expected)
    }

    /// 一部の項目だけが空でも、空の項目だけが省かれます。
    ///
    /// 責務: 項目ごとに独立して空判定されることを確認します(品名だけ・単位だけ)。
    func testOnlyNonEmptyFieldsAreStored() throws {
        let item = try convertedItem(Fixtures.itemJSON(
            component: "coolant",
            operation: "replacement",
            productName: "Product",
            unit: "L"
        ))

        XCTAssertEqual(item.fieldValues[.productName], .text("Product"))
        XCTAssertEqual(item.fieldValues[.quantityUnit], .text("L"))
        XCTAssertNil(item.fieldValues[.partName])
        XCTAssertNil(item.fieldValues[.manufacturer])
        XCTAssertNil(item.fieldValues[.specification])
        XCTAssertNil(item.fieldValues[.quantity])
        XCTAssertEqual(item.fieldValues.count, 4)
    }

    /// 数量 0 は `nil` ではないため、数値として入ります。
    ///
    /// 責務: 「`nil` でなければ `.number`」の境界値を確認します。
    func testZeroQuantityIsStoredAsNumber() throws {
        let item = try convertedItem(Fixtures.itemJSON(component: "coolant", operation: "replacement", quantity: 0))

        XCTAssertEqual(item.fieldValues[.quantity], .number(0))
    }

    /// 旧の部品が `other` の明細は、部品IDなしで旧の部品名がカスタム部品名になります。
    ///
    /// 責務: 自由記録(`partID == nil`)への変換と `customPartName` を確認します。
    func testOtherComponentBecomesFreeRecordWithCustomPartName() throws {
        let item = try convertedItem(Fixtures.itemJSON(component: "other", operation: "repair", partName: "Custom bracket"))

        XCTAssertNil(item.partID)
        XCTAssertEqual(item.customPartName, "Custom bracket")
        XCTAssertEqual(item.fieldValues[.partName], .text("Custom bracket"))
        XCTAssertEqual(item.fieldValues[.legacyComponent], .choice("other"))
    }

    /// `other` 以外の部品では、旧の部品名があってもカスタム部品名は空文字です。
    ///
    /// 責務: 部品名が `fieldValues` にだけ入り、`customPartName` は使われないことを確認します。
    func testKnownComponentKeepsCustomPartNameEmpty() throws {
        let item = try convertedItem(Fixtures.itemJSON(component: "engineOil", operation: "replacement", partName: "Oil"))

        XCTAssertEqual(item.customPartName, "")
        XCTAssertEqual(item.fieldValues[.partName], .text("Oil"))
    }

    /// 記録側は既定値(題名保持・自分で実施・費用なし・完了)になり、残りはそのまま移ります。
    ///
    /// 責務: 記録の既定値(`isTitleCustomized`・`performer`・`totalCost`・`status`)と、
    /// 写真・締結記録・日時・ID・メモの保持を確認します。
    func testRecordDefaultsAndPassThroughValues() throws {
        let json = Fixtures.recordJSON(
            kind: "heavy",
            title: "Engine overhaul",
            items: [Fixtures.itemJSON(component: "engineAssembly", operation: "overhaul")],
            photos: [Fixtures.photoJSON],
            fastenerGroups: [Fixtures.fastenerGroupJSON],
            odometer: 123_456.5,
            deletedAt: 700_000_300
        )

        let record = try Fixtures.convert(json)

        XCTAssertEqual(record.id.rawValue, UUID(uuidString: Fixtures.recordID))
        XCTAssertEqual(record.vehicleID.rawValue, UUID(uuidString: Fixtures.vehicleID))
        XCTAssertEqual(record.title, "Engine overhaul")
        XCTAssertTrue(record.isTitleCustomized)
        XCTAssertEqual(record.performer, .selfService)
        XCTAssertNil(record.totalCost)
        XCTAssertEqual(record.status, .completed)
        XCTAssertEqual(record.notes, "record notes")
        XCTAssertEqual(record.odometerKilometers, 123_456.5)
        XCTAssertEqual(record.photos, [Fixtures.expectedPhoto])
        XCTAssertEqual(record.fastenerGroups, [Fixtures.expectedFastenerGroup])
        XCTAssertEqual(record.performedAt, Date(timeIntervalSinceReferenceDate: Fixtures.performedAt))
        XCTAssertEqual(record.createdAt, Date(timeIntervalSinceReferenceDate: Fixtures.createdAt))
        XCTAssertEqual(record.updatedAt, Date(timeIntervalSinceReferenceDate: Fixtures.updatedAt))
        XCTAssertEqual(record.deletedAt, Date(timeIntervalSinceReferenceDate: 700_000_300))
    }

    /// 走行距離と削除日時がない旧記録は、どちらも `nil` のまま変換されます。
    ///
    /// 責務: 任意項目が欠けた旧記録と、明細なしの記録を確認します。
    func testOptionalRecordFieldsStayNil() throws {
        let record = try Fixtures.convert(Fixtures.recordJSON(kind: "light"))

        XCTAssertNil(record.odometerKilometers)
        XCTAssertNil(record.deletedAt)
        XCTAssertEqual(record.workItems, [])
        XCTAssertEqual(record.photos, [])
        XCTAssertEqual(record.fastenerGroups, [])
    }

    /// 明細を1件だけ含む旧記録を変換し、その明細を返します。
    ///
    /// 責務: 項目の移し方の検証用に先頭明細を取り出します。
    private func convertedItem(_ itemJSON: String) throws -> MaintenanceWorkItem {
        let record = try Fixtures.convert(Fixtures.recordJSON(kind: "light", items: [itemJSON]))
        return try XCTUnwrap(record.workItems.first)
    }
}
