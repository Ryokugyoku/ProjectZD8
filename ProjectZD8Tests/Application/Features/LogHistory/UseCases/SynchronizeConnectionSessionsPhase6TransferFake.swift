import Foundation
@testable import ProjectZD8
import ZD8Domain

/// Phase 6 同期テスト向けの CloudKit 転送境界 Fake です。
@MainActor
final class SynchronizeConnectionSessionsPhase6TransferFake: ConnectionSessionTransferRepository {
    /// CloudKit に存在する検証済み転送一覧です。
    var transfers: [VerifiedConnectionSessionTransfer] = []
    /// CloudKit に存在する Raw Manifest 辞書です。
    var manifestDigests: [ConnectionSessionID: String] = [:]
    /// CloudKit に存在するセッション概要一覧です。
    var remoteMetadata: [ConnectionSessionCloudMetadata] = []
    /// CloudKit に存在する Mac 受領証一覧です。
    var receipts: [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] = []
    /// CloudKit に存在する削除済みセッションID集合です。
    var deletedIDs: Set<ConnectionSessionID> = []
    /// `upload` が呼ばれたセッションID順の記録です。
    private(set) var uploadedSessionIDs: [ConnectionSessionID] = []
    /// `publishMetadata` で公開された概要一覧です。
    private(set) var publishedMetadata: [ConnectionSessionCloudMetadata] = []
    /// `deletedSessionIDs(for:)` が呼ばれた回数です。
    private(set) var deletedSessionIDsCallCount = 0

    /// 検証済み転送をアップロードして固定 Digest を返します。
    ///
    /// 責務: アップロード実行履歴とリモート実在 Manifest を更新します。
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        uploadedSessionIDs.append(package.sessionID)
        let digest = "uploaded-\(package.sessionID.rawValue.uuidString)"
        manifestDigests[package.sessionID] = digest
        return digest
    }

    /// 保持している検証済み転送を返します。
    ///
    /// 責務: ダウンロード要求へテスト用の転送一覧を供給します。
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] {
        transfers
    }

    /// 公開されたセッション概要を記録してリモート一覧へ反映します。
    ///
    /// 責務: `publishMetadata` 呼び出し回数と内容を検証可能にします。
    func publishMetadata(_ metadata: ConnectionSessionCloudMetadata, for accountIdentifier: String) async throws {
        publishedMetadata.append(metadata)
        remoteMetadata.removeAll { $0.session.id == metadata.session.id }
        remoteMetadata.append(metadata)
    }

    /// リモートのセッション概要一覧を返します。
    ///
    /// 責務: 残留メタデータや競合メタデータのダウンロードを再現します。
    func downloadMetadata(for accountIdentifier: String) async throws -> [ConnectionSessionCloudMetadata] {
        remoteMetadata
    }

    /// リモートの Raw Manifest 辞書を返します。
    ///
    /// 責務: 転送本体ではなく Manifest の存在をテストから注入可能にします。
    func downloadTransferManifests(for accountIdentifier: String) async throws -> [ConnectionSessionID: String] {
        manifestDigests
    }

    /// テスト対象外の Mac 受領証公開を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func publishMacReceipt(
        _ receipt: ConnectionSessionMacImportReceipt,
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws {}

    /// 保持している Mac 受領証一覧を返します。
    ///
    /// 責務: 削除済みセッションの受領証除外をテスト可能にします。
    func downloadMacReceipts(
        for accountIdentifier: String
    ) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] {
        receipts
    }

    /// 削除済みセッションID集合を返し、照会回数を記録します。
    ///
    /// 責務: 削除マーカー照会の実行と先行確認を検証可能にします。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        deletedSessionIDsCallCount += 1
        return deletedIDs
    }

    /// テスト対象外の単一セッション削除を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}

    /// テスト対象外のアカウント全削除を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func deleteAll(for accountIdentifier: String) async throws {}
}
