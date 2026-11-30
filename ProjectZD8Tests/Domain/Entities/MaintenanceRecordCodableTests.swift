import Foundation
import XCTest
@testable import ProjectZD8

/// 新形式(`schemaVersion` 2)の整備記録の符号化と復号を検証します。
final class MaintenanceRecordCodableTests: XCTestCase {
    /// すべての項目を使った記録が、符号化と復号で変わらないことを確認します。
    ///
    /// 責務: 5種の項目値・次回目安・費用・実施者・状態・写真・締結記録・削除日時を含む往復を確認します。
    func testFullRecordRoundTrips() throws {
        let record = makeFullRecord()

        let data = try JSONEncoder().encode(record)
        let restored = try JSONDecoder().decode(MaintenanceRecord.self, from: data)

        XCTAssertEqual(restored, record)
        XCTAssertEqual(restored.performer, .shop(name: "Garage"))
        XCTAssertEqual(restored.status, .inProgress)
        XCTAssertEqual(restored.isTitleCustomized, false)
    }

    /// 実施者が自分の記録も往復します。
    ///
    /// 責務: `selfService` と `nil` の費用・走行距離の往復を確認します。
    func testSelfServiceRecordWithoutCostRoundTrips() throws {
        let record = MaintenanceRecord(vehicleID: VehicleID(), title: "Self", performer: .selfService, totalCost: nil)

        let restored = try JSONDecoder().decode(MaintenanceRecord.self, from: JSONEncoder().encode(record))

        XCTAssertEqual(restored, record)
        XCTAssertNil(restored.totalCost)
        XCTAssertNil(restored.odometerKilometers)
    }

    /// 符号化したJSONは `schemaVersion` が 2 で、`kind` キーがありません。
    ///
    /// 責務: 版番号を必ず書き、派生値の `kind` を保存しないことを確認します。
    func testEncodedJSONHasSchemaVersionTwoAndNoKind() throws {
        let object = try encodedObject(makeFullRecord())

        XCTAssertEqual(object["schemaVersion"] as? Int, 2)
        XCTAssertNil(object["kind"])
    }

    /// `fieldValues` はJSONの配列ではなくオブジェクトとして符号化されます。
    ///
    /// 責務: `MaintenanceFieldID` がキーとして文字列で書かれることを確認します。
    func testFieldValuesAreEncodedAsJSONObject() throws {
        let object = try encodedObject(makeFullRecord())

        let items = try XCTUnwrap(object["workItems"] as? [[String: Any]])
        let fieldValues = try XCTUnwrap(items.first?["fieldValues"] as? [String: Any])
        XCTAssertEqual(Set(fieldValues.keys), ["part_name", "quantity", "viscosity", "tire_positions", "replace_filter"])
    }

    /// `schemaVersion` が 3 以上のJSONは復号に失敗します。
    ///
    /// 責務: 将来の版を黙って読まず `DecodingError.dataCorrupted` で拒否することを確認します。
    func testSchemaVersionThreeOrLaterFailsToDecode() throws {
        for version in [3, 4, 99] {
            var object = try encodedObject(makeFullRecord())
            object["schemaVersion"] = version
            let data = try JSONSerialization.data(withJSONObject: object)

            XCTAssertThrowsError(try JSONDecoder().decode(MaintenanceRecord.self, from: data), "version \(version)") { error in
                guard case DecodingError.dataCorrupted = error else {
                    return XCTFail("dataCorrupted が必要です: \(error)")
                }
            }
        }
    }

    /// 版番号が 2 のJSONは通常の形式として復号されます。
    ///
    /// 責務: 旧形式の変換を通らず、そのまま読めることを確認します。
    func testSchemaVersionTwoDecodesAsCurrentFormat() throws {
        let record = makeFullRecord()
        let object = try encodedObject(record)
        let data = try JSONSerialization.data(withJSONObject: object)

        XCTAssertEqual(try JSONDecoder().decode(MaintenanceRecord.self, from: data), record)
    }

    /// 符号化した記録をJSONオブジェクトとして読み戻します。
    ///
    /// 責務: キーや値の形を直接確認するため、辞書へ変換します。
    private func encodedObject(_ record: MaintenanceRecord) throws -> [String: Any] {
        let data = try JSONEncoder().encode(record)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// 全項目を埋めた記録を作ります。
    ///
    /// 責務: 往復検証用に、省略可能な項目と全種類の項目値を含む記録を返します。
    private func makeFullRecord() -> MaintenanceRecord {
        let photo = MaintenancePhoto(
            data: Data([0x01]),
            caption: "Before",
            capturedAt: Date(timeIntervalSinceReferenceDate: 1000)
        )
        let item = MaintenanceWorkItem(
            workType: .periodicReplacement,
            partID: MaintenanceCatalogPartID(rawValue: "engine.lubrication.engine_oil"),
            customPartName: "",
            fieldValues: [
                .partName: .text("Oil"),
                .quantity: .number(3.5),
                MaintenanceFieldID(rawValue: "viscosity"): .choice("0W-20"),
                MaintenanceFieldID(rawValue: "tire_positions"): .choices(["front_left", "front_right"]),
                MaintenanceFieldID(rawValue: "replace_filter"): .flag(true)
            ],
            nextDue: MaintenanceInterval(kilometers: 5000, months: 6),
            cost: Decimal(string: "1234.5"),
            notes: "item notes",
            photoIDs: [photo.id]
        )
        return MaintenanceRecord(
            vehicleID: VehicleID(),
            title: "Oil change",
            isTitleCustomized: false,
            performedAt: Date(timeIntervalSinceReferenceDate: 700_000_000),
            odometerKilometers: 42_000.5,
            performer: .shop(name: "Garage"),
            totalCost: Decimal(string: "9800"),
            notes: "record notes",
            status: .inProgress,
            workItems: [item],
            photos: [photo],
            fastenerGroups: [MaintenanceFastenerGroup(name: "Head", removedCount: 4)],
            createdAt: Date(timeIntervalSinceReferenceDate: 700_000_100),
            updatedAt: Date(timeIntervalSinceReferenceDate: 700_000_200),
            deletedAt: Date(timeIntervalSinceReferenceDate: 700_000_300)
        )
    }
}
