import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `VehicleCascadeDeletionAdaptersTests` で用いる永続化・遠隔ストアの Spy 群です。
final class CascadeEventLog: @unchecked Sendable {
    private(set) var events: [String] = []
    func append(_ event: String) { events.append(event) }
}

final class CascadeMaintenanceRecordRepoSpy: MaintenanceRecordRepository, @unchecked Sendable {
    var stored: [MaintenanceRecord]
    var replaceError: Error?
    private let log: CascadeEventLog?
    private(set) var replacedRecords: [MaintenanceRecord] = []

    init(stored: [MaintenanceRecord], log: CascadeEventLog? = nil) {
        self.stored = stored
        self.log = log
    }

    func records(for accountIdentifier: String) async throws -> [MaintenanceRecord] {
        log?.append("local.records")
        return stored
    }

    func save(_ record: MaintenanceRecord, for accountIdentifier: String) async throws {
        log?.append("local.save")
    }

    func replaceAll(_ records: [MaintenanceRecord], for accountIdentifier: String) async throws {
        log?.append("local.replaceAll")
        if let replaceError { throw replaceError }
        replacedRecords = records
        stored = records
    }
}

@MainActor
final class CascadeMaintenanceRemoteSpy: MaintenanceRemoteStore {
    var remote: [MaintenanceRecord]
    var changeTag: String?
    var saveError: Error?
    var remainingConflicts = 0
    var onSaveConflict: (@MainActor () -> Void)?
    private let log: CascadeEventLog?
    private(set) var savedRecords: [MaintenanceRecord] = []
    private(set) var saveCallCount = 0

    init(remote: [MaintenanceRecord], changeTag: String? = "initial-tag", log: CascadeEventLog? = nil) {
        self.remote = remote
        self.changeTag = changeTag
        self.log = log
    }

    func fetchCatalog(for accountIdentifier: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        log?.append("remote.fetch")
        return MaintenanceRemoteCatalogSnapshot(records: remote, changeTag: changeTag)
    }

    func saveCatalog(_ records: [MaintenanceRecord], expectedChangeTag: String?, for accountIdentifier: String) async throws {
        log?.append("remote.saveCatalog")
        saveCallCount += 1
        if remainingConflicts > 0 {
            remainingConflicts -= 1
            onSaveConflict?()
            throw MaintenanceRemoteStoreError.conflict
        }
        if let saveError { throw saveError }
        savedRecords = records
        remote = records
        changeTag = "tag-\(saveCallCount)"
    }
}

@MainActor
final class CascadeMaintenancePhotoSpy: MaintenancePhotoRemoteStore {
    var deleteError: Error?
    private let log: CascadeEventLog?
    private(set) var deletedPhotoIDs: [Set<UUID>] = []

    init(log: CascadeEventLog? = nil) { self.log = log }

    func existingPhotoIDs(among ids: Set<UUID>, for accountIdentifier: String) async throws -> Set<UUID> { [] }
    func uploadPhoto(_ photo: MaintenancePhoto, for accountIdentifier: String) async throws {}
    func photoData(for ids: Set<UUID>, accountIdentifier: String) async throws -> [UUID: Data] { [:] }

    func deletePhotos(_ ids: Set<UUID>, for accountIdentifier: String) async throws {
        log?.append("photo.deletePhotos")
        if let deleteError { throw deleteError }
        deletedPhotoIDs.append(ids)
    }
}

final class CascadePIDCapabilityErasureSpy: AccountVehiclePIDCapabilityErasureRepository {
    var deleteError: Error?
    private(set) var deletedVehicleIDs: [[VehicleID]] = []

    func deleteCapabilities(for vehicleIDs: [VehicleID]) throws {
        if let deleteError { throw deleteError }
        deletedVehicleIDs.append(vehicleIDs)
    }
}

@MainActor
final class CascadeVehicleRemoteSpy: VehicleRemoteStore {
    var deleteError: Error?
    private(set) var deletedAccounts: [String] = []

    func fetchCatalog(for accountIdentifier: String) async throws -> VehicleRemoteCatalogSnapshot {
        VehicleRemoteCatalogSnapshot(vehicles: [], changeTag: nil)
    }

    func saveCatalog(_ vehicles: [VehicleProfile], expectedChangeTag: String?, for accountIdentifier: String) async throws {}

    func deleteAllVehicleData(for accountIdentifier: String) async throws {
        if let deleteError { throw deleteError }
        deletedAccounts.append(accountIdentifier)
    }
}

@MainActor
final class CascadeLegacyVehicleStoreSpy: LegacyVehicleCatalogMigrationPort {
    var vehicles: [VehicleProfile] = []
    private(set) var clearedAccounts: [String] = []

    func legacyVehicles(for accountIdentifier: String) -> [VehicleProfile] { vehicles }

    func clearLegacyCache(for accountIdentifier: String) {
        clearedAccounts.append(accountIdentifier)
        vehicles = []
    }
}
