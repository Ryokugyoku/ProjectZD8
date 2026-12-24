import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `GRDBVehiclePIDMetricPreferenceRepository` の保存・照会・更新・削除・異常値境界を検証します。
@MainActor
final class GRDBVehiclePIDMetricPreferenceRepositoryTests: XCTestCase {
    private let vehicleA = VehicleID(rawValue: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!)
    private let vehicleB = VehicleID(rawValue: UUID(uuidString: "20000000-0000-0000-0000-000000000002")!)

    /// 車両単位で手動採用元を保存・上書き更新・ソート順取得できることを検証します。
    ///
    /// 責務: 複合PKによる上書き更新、車両分離、および `canonicalMetricKey` 昇順復元を確認します。
    func testSaveLoadAndUpdatePerVehicle() throws {
        let repository = try GRDBVehiclePIDMetricPreferenceRepository(databaseQueue: DatabaseQueue())
        let first = CanonicalMetricPreference(
            vehicleID: vehicleA,
            canonicalMetricKey: "odometer",
            preferredRequest: OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let second = CanonicalMetricPreference(
            vehicleID: vehicleA,
            canonicalMetricKey: "at_fluid_temperature",
            preferredRequest: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3),
            updatedAt: Date(timeIntervalSince1970: 120)
        )
        let otherVehicle = CanonicalMetricPreference(
            vehicleID: vehicleB,
            canonicalMetricKey: "odometer",
            preferredRequest: OBDPIDRequest(service: 0x01, pid: 0xA6),
            updatedAt: Date(timeIntervalSince1970: 130)
        )

        try repository.savePreference(first)
        try repository.savePreference(second)
        try repository.savePreference(otherVehicle)

        let updatedOdometer = CanonicalMetricPreference(
            vehicleID: vehicleA,
            canonicalMetricKey: "odometer",
            preferredRequest: OBDPIDRequest(service: 0x01, pid: 0xA6),
            updatedAt: Date(timeIntervalSince1970: 200)
        )
        try repository.savePreference(updatedOdometer)

        let loadedA = try repository.preferences(for: vehicleA)
        XCTAssertEqual(loadedA, [second, updatedOdometer])
        XCTAssertEqual(try repository.preferences(for: vehicleB), [otherVehicle])
    }

    /// 個別削除と車両一括削除が対象のみを除去することを検証します。
    ///
    /// 責務: `deletePreference(for:vehicleID:)`・空文字ガード・`deletePreferences(for:)` を確認します。
    func testDeleteSingleAndAllPreferencesForVehicle() throws {
        let repository = try GRDBVehiclePIDMetricPreferenceRepository(databaseQueue: DatabaseQueue())
        let pref1 = CanonicalMetricPreference(
            vehicleID: vehicleA,
            canonicalMetricKey: "odometer",
            preferredRequest: OBDPIDRequest(service: 0x01, pid: 0xA6),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let pref2 = CanonicalMetricPreference(
            vehicleID: vehicleA,
            canonicalMetricKey: "steering_angle",
            preferredRequest: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        let prefB = CanonicalMetricPreference(
            vehicleID: vehicleB,
            canonicalMetricKey: "odometer",
            preferredRequest: OBDPIDRequest(service: 0x01, pid: 0xA6),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        try repository.savePreference(pref1)
        try repository.savePreference(pref2)
        try repository.savePreference(prefB)

        try repository.deletePreference(for: "   ", vehicleID: vehicleA)
        XCTAssertEqual(try repository.preferences(for: vehicleA).count, 2)

        try repository.deletePreference(for: " odometer ", vehicleID: vehicleA)
        XCTAssertEqual(try repository.preferences(for: vehicleA), [pref2])

        try repository.deletePreferences(for: vehicleA)
        XCTAssertTrue(try repository.preferences(for: vehicleA).isEmpty)
        XCTAssertEqual(try repository.preferences(for: vehicleB), [prefB])
    }

    /// `vehicleID` の `COLLATE NOCASE` により大文字小文字が混在する UUID でも同一車両として保存・照会・削除できることを検証します。
    ///
    /// 責務: 大文字 UUID で格納された行に対する上書き更新（重複行を作らない）・照会・個別削除・一括削除および `deleteCapabilities(for:)` 連携を確認します。
    func testCollateNoCaseMatchesUppercaseAndLowercaseVehicleIDs() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBVehiclePIDMetricPreferenceRepository(databaseQueue: queue)
        let capabilityRepository = try GRDBVehiclePIDCapabilityRepository(databaseQueue: queue)
        let hexVehicle = VehicleID(rawValue: UUID(uuidString: "AABBCCDD-EEFF-0011-2233-445566778899")!)
        let uppercaseID = hexVehicle.rawValue.uuidString.uppercased()

        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO vehicle_pid_metric_preferences
                        (vehicleID, canonicalMetricKey, preferredService, preferredPID, preferredHeader, updatedAt)
                    VALUES (?, 'odometer', 1, 166, NULL, 100)
                    """,
                arguments: [uppercaseID]
            )
        }

        XCTAssertEqual(try repository.preferences(for: hexVehicle).count, 1)

        // Repository 経由（小文字 UUID）で同キーを上書きしても PK の COLLATE NOCASE で 1 行に保たれること
        let overridePreference = CanonicalMetricPreference(
            vehicleID: hexVehicle,
            canonicalMetricKey: "odometer",
            preferredRequest: OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2),
            updatedAt: Date(timeIntervalSince1970: 200)
        )
        try repository.savePreference(overridePreference)

        let loaded = try repository.preferences(for: hexVehicle)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.preferredRequest, OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2))

        try repository.deletePreference(for: "odometer", vehicleID: hexVehicle)
        XCTAssertTrue(try repository.preferences(for: hexVehicle).isEmpty)

        // 再び大文字 UUID で挿入し、GRDBVehiclePIDCapabilityRepository.deleteCapabilities(for:) でも消去できること
        try queue.write { database in
            try database.execute(
                sql: """
                    INSERT INTO vehicle_pid_metric_preferences
                        (vehicleID, canonicalMetricKey, preferredService, preferredPID, preferredHeader, updatedAt)
                    VALUES (?, 'steering_angle', 34, 4137, 1968, 100)
                    """,
                arguments: [uppercaseID]
            )
        }
        try capabilityRepository.deleteCapabilities(for: [hexVehicle])
        XCTAssertTrue(try repository.preferences(for: hexVehicle).isEmpty)
    }

    /// 空の共通指標キーの保存拒否および破損レコード読込時のエラー送出を検証します。
    ///
    /// 責務: 空キー保存失敗と、CHECK迂回で入った不正Service/PID/Header行のエラー変換を確認します。
    func testSaveRejectsEmptyKeyAndReadRejectsCorruptedRows() throws {
        let queue = try DatabaseQueue()
        let repository = try GRDBVehiclePIDMetricPreferenceRepository(databaseQueue: queue)

        let emptyPref = CanonicalMetricPreference(
            vehicleID: vehicleA,
            canonicalMetricKey: "  ",
            preferredRequest: OBDPIDRequest(service: 0x01, pid: 0x0C),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        XCTAssertThrowsError(try repository.savePreference(emptyPref))

        try insertCorruptedRow(queue, vehicleID: vehicleA.rawValue.uuidString.lowercased(), header: 0x800)
        XCTAssertThrowsError(try repository.preferences(for: vehicleA)) { error in
            XCTAssertTrue(error is DatabaseError)
        }
    }

    /// 制約を迂回した不正レコードをテスト用に挿入します。
    ///
    /// 責務: 11bit範囲外ヘッダー等の復元失敗パスをテストします。
    private func insertCorruptedRow(_ queue: DatabaseQueue, vehicleID: String, header: Int?) throws {
        try queue.writeWithoutTransaction { database in
            try database.execute(sql: "PRAGMA ignore_check_constraints = 1")
            try database.execute(
                sql: """
                    INSERT INTO vehicle_pid_metric_preferences
                        (vehicleID, canonicalMetricKey, preferredService, preferredPID, preferredHeader, updatedAt)
                    VALUES (?, 'odometer', 34, 4325, ?, 0)
                    """,
                arguments: [vehicleID, header]
            )
            try database.execute(sql: "PRAGMA ignore_check_constraints = 0")
        }
    }
}
