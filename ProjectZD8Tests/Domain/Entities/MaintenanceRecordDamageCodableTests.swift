import Foundation
import XCTest
@testable import ProjectZD8

/// 整備記録の `damage`(損傷の記録)の符号化と復号を検証します。
final class MaintenanceRecordDamageCodableTests: XCTestCase {
    private func encodedObject(_ record: MaintenanceRecord) throws -> [String: Any] {
        let data = try JSONEncoder().encode(record)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func makeDamageRecord() -> MaintenanceRecord {
        var record = MaintenanceRecord(vehicleID: VehicleID(), title: "")
        var report = MaintenanceDamageReport()
        report.locations = [.leftFrontDoor, .leftMirror]
        report.kind = .doorDing
        report.size = .medium
        report.sizeCentimeters = 4.5
        report.discoveredPlace = "スーパーの駐車場"
        report.cause = .hitAndRun
        report.status = .repairScheduled
        report.repairRecordID = MaintenanceRecordID()
        record.damage = report
        return record
    }

    /// `damage` キーのないJSONは `damage` が nil の記録として読めます。
    ///
    /// 責務: 既存の保存データ(キーなし)が壊れず、損傷の記録として扱われないことを確認します。
    func testJSONWithoutDamageKeyDecodesAsNil() throws {
        var object = try encodedObject(MaintenanceRecord(vehicleID: VehicleID(), title: "Oil"))
        object.removeValue(forKey: "damage")
        let data = try JSONSerialization.data(withJSONObject: object)

        let restored = try JSONDecoder().decode(MaintenanceRecord.self, from: data)

        XCTAssertNil(restored.damage)
        XCTAssertFalse(restored.isDamageReport)
    }

    /// `damage` ありの記録は、符号化と復号で変わりません。
    ///
    /// 責務: 全項目を埋めた損傷の往復を確認します。
    func testDamageRecordRoundTrips() throws {
        let record = makeDamageRecord()

        let restored = try JSONDecoder().decode(MaintenanceRecord.self, from: JSONEncoder().encode(record))

        XCTAssertEqual(restored, record)
        XCTAssertEqual(restored.damage?.locations, [.leftFrontDoor, .leftMirror])
        XCTAssertEqual(restored.damage?.status, .repairScheduled)
        XCTAssertTrue(restored.isDamageReport)
    }

    /// 既定値だけの損傷も往復し、損傷の記録のままです。
    ///
    /// 責務: 空の場所・nil の種類でも `damage` が nil に化けないことを確認します。
    func testDefaultDamageReportRoundTripsAsDamageRecord() throws {
        var record = MaintenanceRecord(vehicleID: VehicleID(), title: "")
        record.damage = MaintenanceDamageReport()

        let restored = try JSONDecoder().decode(MaintenanceRecord.self, from: JSONEncoder().encode(record))

        XCTAssertEqual(restored.damage, MaintenanceDamageReport())
        XCTAssertTrue(restored.isDamageReport)
    }

    /// `damage` が nil の記録は、JSON に `damage` キーを書きません。
    ///
    /// 責務: nil を書かない(`encodeIfPresent`)ことを確認します。
    func testNilDamageIsNotEncoded() throws {
        let object = try encodedObject(MaintenanceRecord(vehicleID: VehicleID(), title: "Oil"))

        XCTAssertNil(object["damage"])
        XCTAssertFalse(object.keys.contains("damage"))
    }

    /// 損傷の記録は JSON に `damage` キーを書き、版番号は 2 のままです。
    ///
    /// 責務: 書き出しの有無と版番号を確認します。
    func testDamageRecordIsEncodedWithKeyAndSchemaVersionTwo() throws {
        let object = try encodedObject(makeDamageRecord())

        XCTAssertNotNil(object["damage"] as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, 2)
    }

    /// 損傷の記録の `kind` は `light` で、通常の空の記録も `damage` がなければ損傷の記録ではありません。
    ///
    /// 責務: `isDamageReport` と `kind` を確認します。
    func testIsDamageReportAndKind() {
        let damage = makeDamageRecord()
        let plain = MaintenanceRecord(vehicleID: VehicleID(), title: "Oil")

        XCTAssertTrue(damage.isDamageReport)
        XCTAssertEqual(damage.kind, .light)
        XCTAssertFalse(plain.isDamageReport)
    }

    /// 場所の列挙の raw value は snake_case です。
    ///
    /// 責務: 保存形式とローカライズキーの元になる値を確認します。
    func testLocationRawValuesAreSnakeCase() {
        XCTAssertEqual(MaintenanceDamageLocation.allCases.count, 18)
        XCTAssertEqual(MaintenanceDamageLocation.leftFrontDoor.rawValue, "left_front_door")
        XCTAssertEqual(MaintenanceDamageLocation.frontBumper.rawValue, "front_bumper")
        XCTAssertEqual(MaintenanceDamageLocation.wheels.rawValue, "wheels")
    }
}
