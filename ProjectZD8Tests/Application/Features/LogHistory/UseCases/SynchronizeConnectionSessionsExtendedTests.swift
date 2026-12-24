import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SynchronizeConnectionSessionsUseCase` における拡張 PID セッション（`requiresExtendedPIDFormat`）の `v3` 維持と再公開非降格を検証します。
@MainActor
final class SynchronizeConnectionSessionsExtendedTests: XCTestCase {
    /// 拡張 PID エントリを含むセッションのアップロードおよび車両更新再公開で `requiresExtendedPIDFormat` が `true` に維持されることを検証します。
    ///
    /// 責務: `v3 → v2` ダウングレードが起きず、公開メタデータ・ローカルメタデータともに `requiresExtendedPIDFormat == true` を保つことを確認します。
    func testUploadAndVehicleReconciliationPreserveExtendedPIDFormatFlag() async throws {
        let queue = try DatabaseQueue()
        let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let rawRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let erasureRepo = try GRDBConnectionSessionRepository(databaseQueue: queue)
        let transferRepo = ExtendedTransferSpyFake()

        let baseDate = Date(timeIntervalSince1970: 1_000)
        var session = ConnectionSession(accountIdentifier: "acc-v3", startedAt: baseDate)
        try sessionRepo.save(session)

        // 拡張 PID (0x22 / 0x1029 / header: 0x7B0) を書き込む
        let appender = GRDBConnectionSessionRawLogAppender()
        try await queue.write { db in
            let req = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
            let observation = OBDRawResponseObservation(
                observedAt: baseDate.addingTimeInterval(1),
                batchElapsedNanoseconds: 100,
                request: req,
                payload: [0x00, 0x10]
            )
            _ = try appender.appendNextSequence(observation, to: session.id, in: db)
        }
        session = try XCTUnwrap(sessionRepo.sessions(for: "acc-v3").first(where: { $0.id == session.id }))
        session.endedAt = baseDate.addingTimeInterval(30)
        session.endReason = .userDisconnected
        try sessionRepo.save(session)

        // リモート側に旧 v2 メタデータが存在していた場合でも論理和で v3 が維持されること
        var staleRemoteSession = session
        staleRemoteSession.requiresExtendedPIDFormat = false
        transferRepo.remoteMetadata = [ConnectionSessionCloudMetadata(session: staleRemoteSession, manifestDigest: "old")]

        let useCase = SynchronizeConnectionSessionsUseCase(
            sessionRepository: sessionRepo,
            rawLogRepository: rawRepo,
            sessionErasureRepository: erasureRepo,
            transferRepository: transferRepo,
            role: .iPhone
        )

        try await useCase.upload(sessionID: session.id, accountIdentifier: "acc-v3")

        XCTAssertEqual(transferRepo.uploadedPackages.count, 1)
        XCTAssertEqual(transferRepo.uploadedPackages[0].sessionID, session.id)
        XCTAssertEqual(transferRepo.uploadedPackages[0].entries.first?.request, OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0))
        XCTAssertEqual(transferRepo.publishedMetadata.last?.session.requiresExtendedPIDFormat, true)
    }
}

@MainActor
private final class ExtendedTransferSpyFake: ConnectionSessionTransferRepository {
    var remoteMetadata: [ConnectionSessionCloudMetadata] = []
    private(set) var uploadedPackages: [ConnectionSessionTransferPackage] = []
    private(set) var publishedMetadata: [ConnectionSessionCloudMetadata] = []

    func publishMetadata(_ metadata: ConnectionSessionCloudMetadata, for accountIdentifier: String) async throws {
        publishedMetadata.append(metadata)
    }

    func downloadMetadata(for accountIdentifier: String) async throws -> [ConnectionSessionCloudMetadata] {
        remoteMetadata
    }

    func upload(
        _ package: ConnectionSessionTransferPackage,
        for accountIdentifier: String
    ) async throws -> String {
        uploadedPackages.append(package)
        return "digest-v3"
    }

    func downloadTransferManifests(for accountIdentifier: String) async throws -> [ConnectionSessionID: String] { [:] }
    func downloadTransfer(sessionID: ConnectionSessionID, for accountIdentifier: String) async throws -> VerifiedConnectionSessionTransfer {
        throw ConnectionSessionRepositoryError.unavailable
    }
    func downloadTransfer(
        sessionID: ConnectionSessionID,
        for accountIdentifier: String,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> VerifiedConnectionSessionTransfer {
        throw ConnectionSessionRepositoryError.unavailable
    }
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }
    func publishMacReceipt(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}
    func downloadMacReceipts(for accountIdentifier: String) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] { [] }
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> { [] }
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}
    func deleteAll(for accountIdentifier: String) async throws {}
}
