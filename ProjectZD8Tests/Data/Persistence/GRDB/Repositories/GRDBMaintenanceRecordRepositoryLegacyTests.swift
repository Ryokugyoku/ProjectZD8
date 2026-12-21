import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain
import ZD8DomainTestSupport

/// 旧形式のpayloadで保存された整備記録行を、GRDBリポジトリ経由で新形式として読めることを検証します。
@MainActor
final class GRDBMaintenanceRecordRepositoryLegacyTests: XCTestCase {
    private typealias Fixtures = MaintenanceLegacyJSONFixtures

    /// 旧形式のpayloadを直接INSERTした行を、新形式の記録として読めます。
    ///
    /// 責務: 旧payloadから、変換規則どおりの明細・既定値・写真が復元されることを確認します。
    func testLegacyPayloadRowIsReadAsMigratedRecord() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBMaintenanceRecordRepository(databaseQueue: queue)
        let item = Fixtures.itemJSON(component: "engineOil", operation: "replacement", partName: "Oil", quantity: 3.5, unit: "L")
        let json = Fixtures.recordJSON(kind: "light", title: "Oil change", items: [item], photos: [Fixtures.photoJSON])
        try await insertLegacyRow(queue, json: json)

        let records = try await repository.records(for: "account-a")

        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(record.title, "Oil change")
        XCTAssertTrue(record.isTitleCustomized)
        XCTAssertEqual(record.performer, .selfService)
        XCTAssertEqual(record.status, .completed)
        XCTAssertEqual(record.photos, [Fixtures.expectedPhoto])
        let workItem = try XCTUnwrap(record.workItems.first)
        XCTAssertEqual(workItem.workType, .periodicReplacement)
        XCTAssertEqual(workItem.partID, MaintenanceCatalogPartID(rawValue: "engine.lubrication.engine_oil"))
        XCTAssertEqual(workItem.fieldValues[.quantity], .number(3.5))
        XCTAssertEqual(workItem.fieldValues[.quantityUnit], .text("L"))
        XCTAssertEqual(record.kind, .light)
    }

    /// 旧形式の重整備(ユニット載せ替え)は、読み込み後も重整備として扱われます。
    ///
    /// 責務: 旧の `kind` 列が `heavy` の行が、派生の `kind` でも `heavy` になることを確認します。
    func testLegacyHeavyRowStaysHeavy() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBMaintenanceRecordRepository(databaseQueue: queue)
        let item = Fixtures.itemJSON(component: "engineAssembly", operation: "replacement")
        try await insertLegacyRow(queue, json: Fixtures.recordJSON(kind: "heavy", items: [item]))

        let records = try await repository.records(for: "account-a")

        let record = try XCTUnwrap(records.first)
        XCTAssertEqual(record.workItems.first?.workType, .unitSwap)
        XCTAssertEqual(record.kind, .heavy)
    }

    /// 旧形式の行を読んで保存し直すと、payloadは新形式(`schemaVersion` 2、`kind` なし)になります。
    ///
    /// 責務: 移行した記録を保存すると新形式で書かれ、再読込しても内容が変わらないことを確認します。
    func testSavingMigratedRecordRewritesPayloadAsNewFormat() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBMaintenanceRecordRepository(databaseQueue: queue)
        let item = Fixtures.itemJSON(component: "tires", operation: "inspection")
        try await insertLegacyRow(queue, json: Fixtures.recordJSON(kind: "light", items: [item]))
        let loaded = try await repository.records(for: "account-a")
        let migrated = try XCTUnwrap(loaded.first)

        try await repository.save(migrated, for: "account-a")

        let payload = try await queue.read { database in
            try Data.fetchOne(database, sql: "SELECT payload FROM maintenance_records WHERE accountIdentifier = 'account-a'")
        }
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(payload)) as? [String: Any])
        XCTAssertEqual(object["schemaVersion"] as? Int, 2)
        XCTAssertNil(object["kind"])
        let reloaded = try await repository.records(for: "account-a")
        XCTAssertEqual(reloaded, [migrated])
    }

    /// 旧形式の行と新形式の行が同じアカウントに混在しても、全件読めます。
    ///
    /// 責務: 旧データを1件も読めなくしないことと、新しい行との共存を確認します。
    func testLegacyAndNewRowsCoexist() async throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBMaintenanceRecordRepository(databaseQueue: queue)
        try await insertLegacyRow(queue, json: Fixtures.recordJSON(kind: "light", title: "Old"))
        let stamp = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let newRecord = MaintenanceRecord(
            vehicleID: VehicleID(),
            title: "New",
            performedAt: stamp,
            createdAt: stamp,
            updatedAt: stamp
        )
        try await repository.save(newRecord, for: "account-a")

        let records = try await repository.records(for: "account-a")

        XCTAssertEqual(Set(records.map(\.title)), ["Old", "New"])
        XCTAssertTrue(records.contains(newRecord))
    }

    /// 旧形式のpayloadを `maintenance_records` へ直接INSERTします。
    ///
    /// 責務: 旧アプリが保存した行(`kind` 列つき)を再現します。
    private func insertLegacyRow(_ queue: DatabaseQueue, json: String) async throws {
        let performedAt = Date(timeIntervalSinceReferenceDate: Fixtures.performedAt)
        let updatedAt = Date(timeIntervalSinceReferenceDate: Fixtures.updatedAt)
        let kind = json.contains("\"kind\": \"heavy\"") ? "heavy" : "light"
        try await queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO maintenance_records
                        (id, accountIdentifier, vehicleID, kind, performedAt, updatedAt, deletedAt, payload)
                    VALUES (?, 'account-a', ?, ?, ?, ?, NULL, ?)
                    """,
                arguments: [Fixtures.recordID, Fixtures.vehicleID, kind, performedAt, updatedAt, Fixtures.data(json)]
            )
        }
    }
}
