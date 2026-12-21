import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 停止確認同期および履歴モデル同期テスト向けの CloudKit 転送境界 Fake です。
@MainActor
final class StopReviewSyncTransferFake: ConnectionSessionTransferRepository {
    var manifestDigests: [ConnectionSessionID: String] = [:]
    var remoteMetadata: [ConnectionSessionCloudMetadata] = []
    var receipts: [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] = []
    var uploadErrorsBySessionID: [ConnectionSessionID: any Error] = [:]
    var deletedLookupError: (any Error)?
    var onPublishMetadata: ((ConnectionSessionCloudMetadata) -> Void)?
    private(set) var uploadedSessionIDs: [ConnectionSessionID] = []
    private(set) var publishedMetadata: [ConnectionSessionCloudMetadata] = []
    private(set) var deletedQueryCallCount = 0
    private(set) var deletedQueryAccounts: [String] = []
    private var paused = false
    private var continuation: CheckedContinuation<Set<ConnectionSessionID>, Never>?

    /// 初期化します。
    ///
    /// 責務: 空のリモート状態と記録状態で初期化します。
    init() {}

    /// 削除マーカー照会で一時停止するように設定します。
    ///
    /// 責務: 同期実行中への割り込み操作のテスト用同期点を作ります。
    func pauseDeletedQuery() {
        paused = true
    }

    /// 削除マーカー照会が一時停止するまで待機します。
    ///
    /// 責務: 同期割り込みの前提状態が成立するまで実行を待ちます。
    func waitForDeletedQueryPause() async {
        await LocationRecordingBoundedWaiter.waitUntil("削除クエリ一時停止") { self.continuation != nil }
    }

    /// 一時停止中の削除マーカー照会を再開します。
    ///
    /// 責務: 停止していた同期タスクを進行させます。
    func resumeDeletedQuery() {
        paused = false
        continuation?.resume(returning: [])
        continuation = nil
    }

    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        if let error = uploadErrorsBySessionID[package.sessionID] {
            throw error
        }
        uploadedSessionIDs.append(package.sessionID)
        let digest = "uploaded-\(package.sessionID.rawValue.uuidString)"
        manifestDigests[package.sessionID] = digest
        return digest
    }

    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }

    func publishMetadata(_ metadata: ConnectionSessionCloudMetadata, for accountIdentifier: String) async throws {
        onPublishMetadata?(metadata)
        publishedMetadata.append(metadata)
        remoteMetadata.removeAll { $0.session.id == metadata.session.id }
        remoteMetadata.append(metadata)
    }

    func downloadMetadata(for accountIdentifier: String) async throws -> [ConnectionSessionCloudMetadata] {
        remoteMetadata
    }

    func downloadTransferManifests(for accountIdentifier: String) async throws -> [ConnectionSessionID: String] {
        manifestDigests
    }

    func publishMacReceipt(
        _ receipt: ConnectionSessionMacImportReceipt,
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws {}

    func downloadMacReceipts(
        for accountIdentifier: String
    ) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] {
        receipts
    }

    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        deletedQueryCallCount += 1
        deletedQueryAccounts.append(accountIdentifier)
        if let deletedLookupError {
            throw deletedLookupError
        }
        if paused {
            return await withCheckedContinuation { continuation = $0 }
        }
        return []
    }

    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}
    func deleteAll(for accountIdentifier: String) async throws {}
}
