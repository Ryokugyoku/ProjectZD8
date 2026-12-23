import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `LoadAnalysisWorkspaceDataUseCaseTests` および `AnalysisWorkspaceModelTests` で共有する車両・環境・位置テストダブル群です。
@MainActor
final class AnalysisWorkspaceVehicleRepositoryFake: VehicleRepository {
    enum StubError: Error { case loadFailed, saveFailed }

    var vehiclesByAccount: [String: [VehicleProfile]] = [:]
    var loadError: Error?
    var holdsLoad = false
    private(set) var loadCallCount = 0
    private var continuations: [CheckedContinuation<[VehicleProfile], any Error>] = []

    var waitingCount: Int { continuations.count }

    func resumeAll(with result: Result<[VehicleProfile], any Error>) {
        while !continuations.isEmpty {
            resumeContinuation(at: 0, with: result)
        }
    }

    /// 待機中の指定位置にある continuation のみを再開します。
    ///
    /// 責務: 車両切替競合テストで後発リクエストを先行完了させ、遅延返却の順序を決定論的に制御します。
    func resumeContinuation(at index: Int, with result: Result<[VehicleProfile], any Error>) {
        guard continuations.indices.contains(index) else { return }
        let continuation = continuations.remove(at: index)
        switch result {
        case let .success(vehicles): continuation.resume(returning: vehicles)
        case let .failure(error): continuation.resume(throwing: error)
        }
    }

    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        loadCallCount += 1
        if !holdsLoad {
            if let loadError { throw loadError }
            return vehiclesByAccount[accountIdentifier] ?? []
        }
        return try await withCheckedThrowingContinuation { continuations.append($0) }
    }

    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        vehiclesByAccount[accountIdentifier] ?? []
    }

    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {}
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {}
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {}
    func deleteAllVehicles(for accountIdentifier: String) async throws {}
}

/// `nonisolated` な複数セッション環境スナップショット取得を記録するテスト用 Fake です。
nonisolated final class AnalysisEnvironmentRepositoryFake: DrivingEnvironmentSnapshotRepository, @unchecked Sendable {
    var snapshotsBySessionID: [ConnectionSessionID: DrivingEnvironmentSnapshot] = [:]
    var error: Error?
    private(set) var batchRequestedSessionIDs: [[ConnectionSessionID]] = []

    func snapshot(for sessionID: ConnectionSessionID, accountIdentifier: String) throws -> DrivingEnvironmentSnapshot? {
        snapshotsBySessionID[sessionID]
    }

    nonisolated func snapshots(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String
    ) throws -> [ConnectionSessionID: DrivingEnvironmentSnapshot] {
        batchRequestedSessionIDs.append(sessionIDs)
        if let error { throw error }
        return sessionIDs.reduce(into: [:]) { partial, id in
            if let snapshot = snapshotsBySessionID[id] { partial[id] = snapshot }
        }
    }

    func save(_ snapshot: DrivingEnvironmentSnapshot, isPendingRemoteUpload: Bool) throws {}
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) throws {}
    func deleteAll(for accountIdentifier: String) throws {}
    func pendingFetchSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID] { [] }
    func pendingRemoteUploadSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID] { [] }
    func markRemoteUploaded(sessionID: ConnectionSessionID, accountIdentifier: String) throws {}
    func endedSessionIDsWithoutSnapshot(for accountIdentifier: String) throws -> [ConnectionSessionID] { [] }
}
