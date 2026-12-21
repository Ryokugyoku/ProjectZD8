import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SynchronizeVehiclesUseCase` の墓石統合、削除復活防止、不要保存抑止、競合リトライ、キャンセル中断を検証します。
@MainActor
final class SynchronizeVehiclesUseCaseTests: XCTestCase {
    private enum StubError: Error, Equatable {
        case deletionBlocked
    }

    private final class RemoteStoreFake: VehicleRemoteStore {
        var snapshot = VehicleRemoteCatalogSnapshot(vehicles: [], changeTag: nil)
        var saveErrors: [Error] = []
        var onFetchStarted: (() -> Void)?
        private var fetchWaiter: CheckedContinuation<Void, Never>?
        private(set) var savedCatalogs: [(vehicles: [VehicleProfile], expectedChangeTag: String?, account: String)] = []

        func resumeFetch() {
            fetchWaiter?.resume()
            fetchWaiter = nil
        }

        func fetchCatalog(for accountIdentifier: String) async throws -> VehicleRemoteCatalogSnapshot {
            if let callback = onFetchStarted {
                onFetchStarted = nil
                await withCheckedContinuation { continuation in
                    fetchWaiter = continuation
                    callback()
                }
            }
            return snapshot
        }

        func saveCatalog(_ vehicles: [VehicleProfile], expectedChangeTag: String?, for accountIdentifier: String) async throws {
            savedCatalogs.append((vehicles, expectedChangeTag, accountIdentifier))
            if !saveErrors.isEmpty {
                throw saveErrors.removeFirst()
            }
            snapshot = VehicleRemoteCatalogSnapshot(vehicles: vehicles, changeTag: "tag-\(savedCatalogs.count)")
        }

        func deleteAllVehicleData(for accountIdentifier: String) async throws {}
    }

    private final class RecordingVehicleRepositoryProxy: VehicleRepository {
        private let base: GRDBVehicleRepository
        private(set) var replaceAllCallCount = 0

        init(base: GRDBVehicleRepository) { self.base = base }

        func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
            try await base.loadVehicles(for: accountIdentifier)
        }

        func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
            try await base.allVehiclesIncludingDeleted(for: accountIdentifier)
        }

        func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {
            try await base.saveVehicle(vehicle, for: accountIdentifier)
        }

        func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {
            replaceAllCallCount += 1
            try await base.replaceAll(vehicles, for: accountIdentifier)
        }

        func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {
            try await base.deleteVehicle(id: id, for: accountIdentifier)
        }

        func deleteAllVehicles(for accountIdentifier: String) async throws {
            try await base.deleteAllVehicles(for: accountIdentifier)
        }
    }

    private final class LegacyPortFake: LegacyVehicleCatalogMigrationPort {
        var vehicles: [VehicleProfile] = []
        private(set) var cleared = false
        func legacyVehicles(for accountIdentifier: String) -> [VehicleProfile] { vehicles }
        func clearLegacyCache(for accountIdentifier: String) { cleared = true; vehicles = [] }
    }

    /// 遠隔・ローカルともに空、または遠隔と完全一致するときは無駄な `saveCatalog` を呼ばないことを検証します。
    ///
    /// 責務: `shouldSaveRemote` の最適化条件（空初回・既存完全一致）を確認します。
    func testSkipsRemoteSaveWhenEmptyOrAlreadyInSync() async throws {
        let local = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let remote = RemoteStoreFake()
        let useCase = SynchronizeVehiclesUseCase(localRepository: local, remoteStore: remote)

        let emptyResult = try await useCase.execute(accountIdentifier: "acc")
        XCTAssertTrue(emptyResult.isEmpty)
        XCTAssertTrue(remote.savedCatalogs.isEmpty)

        let existing = VehicleProfile(vin: "VIN-1", name: "BRZ", updatedAt: Date(timeIntervalSince1970: 100))
        try await local.saveVehicle(existing, for: "acc")
        remote.snapshot = VehicleRemoteCatalogSnapshot(vehicles: [existing], changeTag: "tag-1")

        let synced = try await useCase.execute(accountIdentifier: "acc")
        XCTAssertEqual(synced, [existing])
        XCTAssertTrue(remote.savedCatalogs.isEmpty)
    }

    /// 削除墓石が古い生存レコードを上書きし、削除された車両が復活せず、返却配列からは除外されることを検証します。
    ///
    /// 責務: `updatedAt` ベースマージ、墓石優先、ローカル・遠隔双方への墓石保持を確認します。
    func testTombstonePreventsResurrectionAcrossLocalAndRemote() async throws {
        let local = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let remote = RemoteStoreFake()
        let legacy = LegacyPortFake()

        let deletedLocallyID = VehicleID()
        let deletedLocally = VehicleProfile(
            id: deletedLocallyID,
            vin: "VIN-DEL-LOCAL",
            name: "Local Deleted",
            photoData: nil,
            updatedAt: Date(timeIntervalSince1970: 200),
            deletedAt: Date(timeIntervalSince1970: 200)
        )
        let staleRemote = VehicleProfile(
            id: deletedLocallyID,
            vin: "VIN-DEL-LOCAL",
            name: "Local Deleted",
            photoData: Data([0x01]),
            updatedAt: Date(timeIntervalSince1970: 100),
            deletedAt: nil
        )
        let deletedRemotelyID = VehicleID()
        let staleLocal = VehicleProfile(
            id: deletedRemotelyID,
            vin: "VIN-DEL-REMOTE",
            name: "Remote Deleted",
            updatedAt: Date(timeIntervalSince1970: 150),
            deletedAt: nil
        )
        let deletedRemotely = VehicleProfile(
            id: deletedRemotelyID,
            vin: "VIN-DEL-REMOTE",
            name: "Remote Deleted",
            updatedAt: Date(timeIntervalSince1970: 150),
            deletedAt: Date(timeIntervalSince1970: 150)
        )
        let legacySurviving = VehicleProfile(vin: "VIN-LEG", name: "Legacy", updatedAt: Date(timeIntervalSince1970: 300))

        try await local.saveVehicle(deletedLocally, for: "acc")
        try await local.saveVehicle(staleLocal, for: "acc")
        remote.snapshot = VehicleRemoteCatalogSnapshot(vehicles: [staleRemote, deletedRemotely], changeTag: "tag-0")
        legacy.vehicles = [legacySurviving]

        let useCase = SynchronizeVehiclesUseCase(localRepository: local, remoteStore: remote, legacyMigration: legacy)
        let active = try await useCase.execute(accountIdentifier: "acc")

        XCTAssertEqual(active.map(\.id), [legacySurviving.id])
        XCTAssertTrue(legacy.cleared)
        let storedAll = try await local.allVehiclesIncludingDeleted(for: "acc")
        XCTAssertEqual(storedAll.count, 3)
        XCTAssertNotNil(storedAll.first(where: { $0.id == deletedLocallyID })?.deletedAt)
        XCTAssertNotNil(storedAll.first(where: { $0.id == deletedRemotelyID })?.deletedAt)
        XCTAssertEqual(remote.savedCatalogs.last?.expectedChangeTag, "tag-0")
        XCTAssertEqual(remote.savedCatalogs.last?.vehicles.count, 3)
    }

    /// 楽観ロック競合（`.conflict`）時に最新ローカル・遠隔を再読込してリトライし、3 回すべて競合なら `.conflict` を送出することを検証します。
    ///
    /// 責務: `maxConflictRetryCount = 3` のリトライ回復および上限超過時の失敗送出を確認します。
    func testRetriesOnConflictAndThrowsAfterMaxAttempts() async throws {
        let local = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let remote = RemoteStoreFake()
        let vehicle = VehicleProfile(vin: "VIN-RETRY", name: "Retry", updatedAt: Date(timeIntervalSince1970: 100))
        try await local.saveVehicle(vehicle, for: "acc")

        // 2 回競合後に 3 回目で成功
        remote.saveErrors = [VehicleRemoteStoreError.conflict, VehicleRemoteStoreError.conflict]
        let useCase = SynchronizeVehiclesUseCase(localRepository: local, remoteStore: remote)
        let result = try await useCase.execute(accountIdentifier: "acc")

        XCTAssertEqual(result, [vehicle])
        XCTAssertEqual(remote.savedCatalogs.count, 3)

        // 3 回すべて競合なら失敗送出
        let local2 = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        try await local2.saveVehicle(vehicle, for: "acc")
        let remote2 = RemoteStoreFake()
        remote2.saveErrors = [
            VehicleRemoteStoreError.conflict,
            VehicleRemoteStoreError.conflict,
            VehicleRemoteStoreError.conflict
        ]
        let failingUseCase = SynchronizeVehiclesUseCase(localRepository: local2, remoteStore: remote2)
        do {
            _ = try await failingUseCase.execute(accountIdentifier: "acc")
            XCTFail("3 回競合後は VehicleRemoteStoreError.conflict を送出する必要があります")
        } catch {
            XCTAssertEqual(error as? VehicleRemoteStoreError, .conflict)
        }
        XCTAssertEqual(remote2.savedCatalogs.count, 3)
    }

    /// アカウント削除チェック失敗および `fetchCatalog` 中のタスクキャンセル時に
    /// `replaceAll` / `saveCatalog` / `clearLegacyCache` を呼ばず中断することを検証します。
    ///
    /// 責務: 削除済みアカウントの同期抑止と、遠隔フェッチ進行中・完了直後の途中キャンセル安全性を確認します。
    func testStopsOnAccountDeletionCheckFailureAndTaskCancellation() async throws {
        let local = try GRDBVehicleRepository(databaseQueue: DatabaseQueue())
        let remote = RemoteStoreFake()
        let blockedUseCase = SynchronizeVehiclesUseCase(
            localRepository: local,
            remoteStore: remote,
            accountDeletionCheck: { _ in throw StubError.deletionBlocked }
        )

        do {
            _ = try await blockedUseCase.execute(accountIdentifier: "acc")
            XCTFail("削除チェック失敗が伝播する必要があります")
        } catch {
            XCTAssertEqual(error as? StubError, .deletionBlocked)
        }

        let localSpy = RecordingVehicleRepositoryProxy(base: local)
        let legacy = LegacyPortFake()
        let localVehicle = VehicleProfile(vin: "VIN-LOCAL", name: "Local", updatedAt: Date(timeIntervalSince1970: 100))
        let remoteVehicle = VehicleProfile(vin: "VIN-REMOTE", name: "Remote", updatedAt: Date(timeIntervalSince1970: 200))
        let legacyVehicle = VehicleProfile(vin: "VIN-LEG", name: "Legacy", updatedAt: Date(timeIntervalSince1970: 300))
        try await local.saveVehicle(localVehicle, for: "acc")
        remote.snapshot = VehicleRemoteCatalogSnapshot(vehicles: [remoteVehicle], changeTag: "tag-1")
        legacy.vehicles = [legacyVehicle]

        let cancelUseCase = SynchronizeVehiclesUseCase(
            localRepository: localSpy,
            remoteStore: remote,
            legacyMigration: legacy
        )
        var fetchStarted = false
        remote.onFetchStarted = { fetchStarted = true }

        let syncTask = Task {
            try await cancelUseCase.execute(accountIdentifier: "acc")
        }
        try await BLEBoundedWaiter.waitUntil("fetchCatalog 開始") { fetchStarted }

        syncTask.cancel()
        remote.resumeFetch()

        do {
            _ = try await syncTask.value
            XCTFail("途中キャンセル時は CancellationError を送出する必要があります")
        } catch is CancellationError {
            // 期待通り
        }
        XCTAssertEqual(localSpy.replaceAllCallCount, 0)
        XCTAssertTrue(remote.savedCatalogs.isEmpty)
        XCTAssertFalse(legacy.cleared)
        let storedAfterCancel = try await local.loadVehicles(for: "acc")
        XCTAssertEqual(storedAfterCancel, [localVehicle])
    }
}
