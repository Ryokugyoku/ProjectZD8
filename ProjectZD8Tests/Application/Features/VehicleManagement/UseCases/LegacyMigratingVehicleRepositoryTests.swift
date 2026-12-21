import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LegacyMigratingVehicleRepository` のオフライン・非空 DB 移行、失敗時旧キャッシュ保持、並行移行排他を検証します。
@MainActor
final class LegacyMigratingVehicleRepositoryTests: XCTestCase {
    private final class LegacyPortFake: LegacyVehicleCatalogMigrationPort {
        var vehiclesByAccount: [String: [VehicleProfile]] = [:]
        private(set) var readCount = 0
        private(set) var clearedAccounts: [String] = []

        func legacyVehicles(for accountIdentifier: String) -> [VehicleProfile] {
            readCount += 1
            return vehiclesByAccount[accountIdentifier] ?? []
        }

        func clearLegacyCache(for accountIdentifier: String) {
            clearedAccounts.append(accountIdentifier)
            vehiclesByAccount[accountIdentifier] = nil
        }
    }

    private final class GatedVehicleRepositoryFake: VehicleRepository {
        var storage: [String: [VehicleProfile]] = [:]
        var onAllVehiclesReadStarted: (() -> Void)?
        private var readWaiter: CheckedContinuation<Void, Never>?
        private(set) var replaceAllCallCount = 0
        private(set) var allVehiclesReadCount = 0
        private(set) var deletedAllAccounts: [String] = []

        func resumeRead() {
            readWaiter?.resume()
            readWaiter = nil
        }

        func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
            (storage[accountIdentifier] ?? []).filter { $0.deletedAt == nil }
        }

        func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
            allVehiclesReadCount += 1
            if let callback = onAllVehiclesReadStarted {
                onAllVehiclesReadStarted = nil
                await withCheckedContinuation { continuation in
                    readWaiter = continuation
                    callback()
                }
            }
            return storage[accountIdentifier] ?? []
        }

        func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {
            var list = storage[accountIdentifier] ?? []
            list.removeAll { $0.id == vehicle.id }
            list.append(vehicle)
            storage[accountIdentifier] = list
        }

        func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {
            replaceAllCallCount += 1
            storage[accountIdentifier] = vehicles
        }

        func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {}

        func deleteAllVehicles(for accountIdentifier: String) async throws {
            deletedAllAccounts.append(accountIdentifier)
            storage[accountIdentifier] = nil
        }
    }

    /// オフラインかつ GRDB が空でない状態でも、元の `updatedAt` を保持して決定論的にマージし、確定後に旧キャッシュを消すことを検証します。
    ///
    /// 責務: 空でない DB での更新日時比較マージ（新しい側優先・同刻墓石優先）と移行後クリアを確認します。
    func testMigratesDeterministicallyIntoNonEmptyGRDBKeepingOriginalTimestamps() async throws {
        let grdb = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let legacyStore = LegacyPortFake()
        let sharedOlderID = VehicleID()
        let sharedNewerID = VehicleID()
        let legacyOnly = VehicleProfile(vin: "VIN-LEGACY", name: "Legacy Only", updatedAt: Date(timeIntervalSince1970: 50))
        let grdbNewer = VehicleProfile(id: sharedOlderID, vin: "VIN-1", name: "GRDB Newer", updatedAt: Date(timeIntervalSince1970: 300))
        let legacyOlder = VehicleProfile(id: sharedOlderID, vin: "VIN-1", name: "Legacy Older", updatedAt: Date(timeIntervalSince1970: 100))
        let grdbOlder = VehicleProfile(id: sharedNewerID, vin: "VIN-2", name: "GRDB Older", updatedAt: Date(timeIntervalSince1970: 150))
        let legacyNewer = VehicleProfile(id: sharedNewerID, vin: "VIN-2", name: "Legacy Newer", updatedAt: Date(timeIntervalSince1970: 250))

        try await grdb.saveVehicle(grdbNewer, for: "account")
        try await grdb.saveVehicle(grdbOlder, for: "account")
        legacyStore.vehiclesByAccount["account"] = [legacyOnly, legacyOlder, legacyNewer]

        let repository = LegacyMigratingVehicleRepository(base: grdb, legacyMigration: legacyStore)
        let loaded = try await repository.loadVehicles(for: "account")

        XCTAssertEqual(loaded.map(\.name), ["GRDB Newer", "Legacy Newer", "Legacy Only"])
        XCTAssertEqual(loaded.first(where: { $0.id == legacyOnly.id })?.updatedAt, Date(timeIntervalSince1970: 50))
        XCTAssertEqual(legacyStore.clearedAccounts, ["account"])
        XCTAssertTrue(legacyStore.legacyVehicles(for: "account").isEmpty)
    }

    /// `allVehiclesIncludingDeleted`, `saveVehicle`, `replaceAll`, `deleteVehicle` 全経路で旧キャッシュが取りこぼされず移行されることを検証します。
    ///
    /// 責務: 読込以外の全操作経路からでも旧キャッシュ移行が先行することを確認します。
    func testSaveReplaceAllAndDeleteTriggerMigrationBeforeBaseOperation() async throws {
        let legacyVehicle = VehicleProfile(vin: "VIN-OLD", name: "Old", updatedAt: Date(timeIntervalSince1970: 10))
        let newVehicle = VehicleProfile(vin: "VIN-NEW", name: "New", updatedAt: Date(timeIntervalSince1970: 20))

        // saveVehicle 経路
        let grdb1 = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let legacy1 = LegacyPortFake()
        legacy1.vehiclesByAccount["a"] = [legacyVehicle]
        let repo1 = LegacyMigratingVehicleRepository(base: grdb1, legacyMigration: legacy1)
        try await repo1.saveVehicle(newVehicle, for: "a")
        let savedList = try await grdb1.loadVehicles(for: "a")
        XCTAssertEqual(savedList.count, 2)
        XCTAssertEqual(legacy1.clearedAccounts, ["a"])

        // replaceAll 経路
        let grdb2 = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let legacy2 = LegacyPortFake()
        legacy2.vehiclesByAccount["a"] = [legacyVehicle]
        let repo2 = LegacyMigratingVehicleRepository(base: grdb2, legacyMigration: legacy2)
        try await repo2.replaceAll([newVehicle], for: "a")
        let replacedList = try await grdb2.loadVehicles(for: "a")
        XCTAssertEqual(replacedList, [newVehicle])
        XCTAssertEqual(legacy2.clearedAccounts, ["a"])

        // deleteVehicle 経路
        let grdb3 = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let legacy3 = LegacyPortFake()
        legacy3.vehiclesByAccount["a"] = [legacyVehicle]
        let repo3 = LegacyMigratingVehicleRepository(base: grdb3, legacyMigration: legacy3)
        try await repo3.deleteVehicle(id: legacyVehicle.id, for: "a")
        let activeAfterDelete = try await grdb3.loadVehicles(for: "a")
        let allAfterDelete = try await grdb3.allVehiclesIncludingDeleted(for: "a")
        XCTAssertTrue(activeAfterDelete.isEmpty)
        XCTAssertEqual(allAfterDelete.count, 1)
        XCTAssertEqual(legacy3.clearedAccounts, ["a"])
    }

    /// DB 書込失敗時は旧 `UserDefaults` キャッシュを削除しないことを検証します。
    ///
    /// 責務: `UnavailableVehicleRepository` などの障害時にデータ消失が起きないことを確認します。
    func testDoesNotClearLegacyCacheWhenBaseRepositoryFails() async {
        let legacy = LegacyPortFake()
        let vehicle = VehicleProfile(vin: "VIN-KEEP", name: "Keep")
        legacy.vehiclesByAccount["a"] = [vehicle]
        let repository = LegacyMigratingVehicleRepository(base: UnavailableVehicleRepository(), legacyMigration: legacy)

        do {
            _ = try await repository.allVehiclesIncludingDeleted(for: "a")
            XCTFail("UnavailableVehicleRepository はエラーを送出する必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRepositoryError, .unavailable)
        }
        XCTAssertTrue(legacy.clearedAccounts.isEmpty)
        XCTAssertEqual(legacy.vehiclesByAccount["a"], [vehicle])
    }

    /// 同一アカウントへの並行呼び出しで移行が 1 回だけ直列実行され、`deleteAllVehicles` が DB と旧キャッシュを両方削除することを検証します。
    ///
    /// 責務: `inFlightMigrations` の排他共有と `deleteAllVehicles` による全消去を確認します。
    func testConcurrentAccessSharesSingleInFlightMigrationAndDeleteAllClearsBoth() async throws {
        let base = GatedVehicleRepositoryFake()
        let legacy = LegacyPortFake()
        let vehicle = VehicleProfile(vin: "VIN-CONCURRENT", name: "Concurrent")
        legacy.vehiclesByAccount["a"] = [vehicle]
        let repository = LegacyMigratingVehicleRepository(base: base, legacyMigration: legacy)

        var readStarted = false
        base.onAllVehiclesReadStarted = { readStarted = true }

        let firstTask = Task { try await repository.loadVehicles(for: "a") }
        try await BLEBoundedWaiter.waitUntil("1回目の移行読込開始") { readStarted }

        let secondTask = Task { try await repository.allVehiclesIncludingDeleted(for: "a") }
        try await BLEBoundedWaiter.settle()
        base.resumeRead()

        let loaded1 = try await firstTask.value
        let loaded2 = try await secondTask.value

        XCTAssertEqual(loaded1, [vehicle])
        XCTAssertEqual(loaded2, [vehicle])
        XCTAssertEqual(base.replaceAllCallCount, 1)
        XCTAssertEqual(legacy.clearedAccounts, ["a"])

        legacy.vehiclesByAccount["a"] = [vehicle]
        try await repository.deleteAllVehicles(for: "a")
        XCTAssertEqual(base.deletedAllAccounts, ["a"])
        XCTAssertNil(legacy.vehiclesByAccount["a"])
    }
}
