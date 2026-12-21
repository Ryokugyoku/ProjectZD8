import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 読込・保存・削除の非同期完了をテストから手動再開できる車両リポジトリ Fake です。
@MainActor
final class ControllableVehicleRepository: VehicleRepository {
    var vehiclesByAccount: [String: [VehicleProfile]] = [:]
    var heldLoadAccounts: Set<String> = []
    var holdsSave = false
    var holdsDelete = false
    private(set) var loadCalls: [String] = []
    private(set) var savedCalls: [(vehicleID: VehicleID, account: String)] = []
    private var loadContinuations: [String: CheckedContinuation<[VehicleProfile], Error>] = [:]
    private var saveContinuations: [CheckedContinuation<Void, Error>] = []
    private var deleteContinuation: CheckedContinuation<Void, Error>?

    var saveContinuationsCount: Int { saveContinuations.count }
    var isWaitingDelete: Bool { deleteContinuation != nil }

    func loadContinuation(for account: String) -> CheckedContinuation<[VehicleProfile], Error>? {
        loadContinuations[account]
    }

    func resumeLoad(for account: String, with result: Result<[VehicleProfile], Error>) {
        let continuation = loadContinuations.removeValue(forKey: account)
        continuation?.resume(with: result)
    }

    func resumeNextSave(with result: Result<Void, Error>) {
        holdsSave = false
        guard !saveContinuations.isEmpty else { return }
        saveContinuations.removeFirst().resume(with: result)
    }

    func resumeDelete(with result: Result<Void, Error>) {
        holdsDelete = false
        let continuation = deleteContinuation
        deleteContinuation = nil
        continuation?.resume(with: result)
    }

    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        loadCalls.append(accountIdentifier)
        if heldLoadAccounts.contains(accountIdentifier) {
            return try await withCheckedThrowingContinuation { continuation in
                loadContinuations[accountIdentifier] = continuation
            }
        }
        return (vehiclesByAccount[accountIdentifier] ?? []).filter { $0.deletedAt == nil }
    }

    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        vehiclesByAccount[accountIdentifier] ?? []
    }

    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {
        savedCalls.append((vehicle.id, accountIdentifier))
        if holdsSave {
            try await withCheckedThrowingContinuation { continuation in
                saveContinuations.append(continuation)
            }
            return
        }
        var current = vehiclesByAccount[accountIdentifier] ?? []
        current.removeAll { $0.id == vehicle.id }
        current.append(vehicle)
        vehiclesByAccount[accountIdentifier] = current
    }

    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {
        vehiclesByAccount[accountIdentifier] = vehicles
    }

    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {
        if holdsDelete {
            try await withCheckedThrowingContinuation { continuation in
                deleteContinuation = continuation
            }
            return
        }
        vehiclesByAccount[accountIdentifier]?.removeAll { $0.id == id }
    }

    func deleteAllVehicles(for accountIdentifier: String) async throws {
        vehiclesByAccount[accountIdentifier] = nil
    }
}

/// 車両識別の非同期完了を制御できる Fake です。
@MainActor
final class ControllableVehicleIdentificationPort: VehicleIdentificationPort {
    var holds = false
    private var continuation: CheckedContinuation<VehicleIdentificationSnapshot, Error>?
    var isWaiting: Bool { continuation != nil }

    func resume(with result: Result<VehicleIdentificationSnapshot, Error>) {
        holds = false
        let current = continuation
        continuation = nil
        current?.resume(with: result)
    }

    func identifyVehicle(using endpoint: OBDConnectionEndpoint) async throws -> VehicleIdentificationSnapshot {
        if holds {
            return try await withCheckedThrowingContinuation { continuation = $0 }
        }
        throw VehicleIdentificationError.responseTimedOut
    }
}

/// 画像取込の非同期完了を URL 指定または FIFO で制御できる Fake です。
@MainActor
final class ControllableVehiclePhotoImporter: VehiclePhotoImportPort {
    var holds = false
    private var continuations: [(url: URL, continuation: CheckedContinuation<Data, Error>)] = []
    var pendingCount: Int { continuations.count }

    /// 最古の保留中リクエストを再開します。
    ///
    /// 責務: 先頭に積まれた写真取込待機をテスト指定の結果で完了させます。
    func resumeOldest(with result: Result<Data, Error>) {
        guard !continuations.isEmpty else { return }
        continuations.removeFirst().continuation.resume(with: result)
    }

    /// 指定 URL に一致する保留中リクエストを再開します。
    ///
    /// 責務: 後続取込を先に完了させ、キャンセル済み先行取込の遅延完了を再現できるようにします。
    func resume(at url: URL, with result: Result<Data, Error>) {
        guard let index = continuations.firstIndex(where: { $0.url == url }) else { return }
        continuations.remove(at: index).continuation.resume(with: result)
    }

    func importPhoto(at url: URL) async throws -> Data {
        if holds {
            return try await withCheckedThrowingContinuation { continuation in
                continuations.append((url, continuation))
            }
        }
        return Data([0x01])
    }
}
