import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModelGarageWorkflowTests` 用の削除セッション Spy です。
@MainActor
final class GarageWorkflowDeleteDependenciesSpy:
    ConnectionSessionRepository,
    ConnectionSessionErasureRepository,
    ConnectionSessionTransferRepository {
    var storedSessions: [ConnectionSession] = []
    var onDeleteSessionStarted: (() -> Void)?
    private var waiter: CheckedContinuation<Void, Never>?
    private(set) var deleteCallCount = 0

    func resumeDelete() {
        waiter?.resume()
        waiter = nil
    }

    func save(_ session: ConnectionSession) throws {}
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] { storedSessions }
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) throws {}
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String { "digest" }
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }
    func publishMacReceipt(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}
    func downloadMacReceipts(for accountIdentifier: String) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] { [] }
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> { [] }
    func deleteAll(for accountIdentifier: String) async throws {}

    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {
        deleteCallCount += 1
        if let callback = onDeleteSessionStarted {
            onDeleteSessionStarted = nil
            await withCheckedContinuation { continuation in
                waiter = continuation
                callback()
            }
        }
    }
}
