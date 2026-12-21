import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModelGarageWorkflowTests` 用のゲート付きテストダブル群です。
@MainActor
final class GarageWorkflowVehicleRepositoryFake: VehicleRepository {
    enum StubError: Error { case loadFailed, saveFailed }

    var vehiclesByAccount: [String: [VehicleProfile]] = [:]
    var loadError: Error?
    var saveError: Error?
    var onLoadStarted: (() -> Void)?
    var onSaveStarted: (() -> Void)?
    private var loadWaiter: CheckedContinuation<Void, Never>?
    private var saveWaiter: CheckedContinuation<Void, Never>?
    private(set) var saveCallCount = 0

    func resumeLoad() {
        loadWaiter?.resume()
        loadWaiter = nil
    }

    func resumeSave() {
        saveWaiter?.resume()
        saveWaiter = nil
    }

    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        if let callback = onLoadStarted {
            onLoadStarted = nil
            await withCheckedContinuation { continuation in
                loadWaiter = continuation
                callback()
            }
        }
        try Task.checkCancellation()
        if let loadError { throw loadError }
        return (vehiclesByAccount[accountIdentifier] ?? []).filter { $0.deletedAt == nil }
    }

    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        if let loadError { throw loadError }
        return vehiclesByAccount[accountIdentifier] ?? []
    }

    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {
        saveCallCount += 1
        if let callback = onSaveStarted {
            onSaveStarted = nil
            await withCheckedContinuation { continuation in
                saveWaiter = continuation
                callback()
            }
        }
        try Task.checkCancellation()
        if let saveError { throw saveError }
        var list = vehiclesByAccount[accountIdentifier] ?? []
        list.removeAll { $0.id == vehicle.id }
        list.append(vehicle)
        vehiclesByAccount[accountIdentifier] = list
    }

    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {
        vehiclesByAccount[accountIdentifier] = vehicles
    }

    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {
        vehiclesByAccount[accountIdentifier]?.removeAll { $0.id == id }
    }

    func deleteAllVehicles(for accountIdentifier: String) async throws {
        vehiclesByAccount[accountIdentifier] = nil
    }
}

@MainActor
final class GarageWorkflowPhotoImporterFake: VehiclePhotoImportPort {
    enum StubError: Error { case importFailed }

    var importedData = Data([0xCA, 0xFE])
    var error: Error?
    var onImportStarted: (() -> Void)?
    private var waiter: CheckedContinuation<Void, Never>?

    func resumeImport() {
        waiter?.resume()
        waiter = nil
    }

    func importPhoto(at url: URL) async throws -> Data {
        if let callback = onImportStarted {
            onImportStarted = nil
            await withCheckedContinuation { continuation in
                waiter = continuation
                callback()
            }
        }
        try Task.checkCancellation()
        if let error { throw error }
        return importedData
    }
}

@MainActor
final class GarageWorkflowRemoteStoreFake: VehicleRemoteStore {
    enum StubError: Error { case syncFailed }

    var error: Error?
    var snapshot = VehicleRemoteCatalogSnapshot(vehicles: [], changeTag: nil)

    func fetchCatalog(for accountIdentifier: String) async throws -> VehicleRemoteCatalogSnapshot {
        if let error { throw error }
        return snapshot
    }

    func saveCatalog(_ vehicles: [VehicleProfile], expectedChangeTag: String?, for accountIdentifier: String) async throws {
        if let error { throw error }
    }

    func deleteAllVehicleData(for accountIdentifier: String) async throws {}
}
