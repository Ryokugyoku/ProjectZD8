import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryModelPhase6Tests` 向けの CloudKit 転送 Fake です。
@MainActor
final class ConnectionHistoryModelPhase6TransferFake: ConnectionSessionTransferRepository {
    /// 返す削除済みセッションID集合です。
    var deletedIDs: Set<ConnectionSessionID> = []
    /// 削除マーカー照会で一時停止する回数上限です（0 の場合は停止しません）。
    var pauseDeletedQueryUpToCallCount = 0
    /// `deletedSessionIDs(for:)` が呼ばれた回数です。
    private(set) var deletedQueryCallCount = 0
    /// `upload` が呼ばれたセッションID一覧です。
    private(set) var uploadedSessionIDs: [ConnectionSessionID] = []
    /// 削除マーカー照会を停止する継続です。
    private var deletedQueryContinuation: CheckedContinuation<Set<ConnectionSessionID>, Never>?

    /// 停止中の削除マーカー照会があるかを示します。
    var isDeletedQueryPaused: Bool { deletedQueryContinuation != nil }

    /// 転送をアップロードして固定 Digest を返します。
    ///
    /// 責務: Raw アップロードが呼ばれたかどうかの検証を記録します。
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        uploadedSessionIDs.append(package.sessionID)
        return "digest-\(package.sessionID.rawValue.uuidString)"
    }

    /// テスト対象外の転送取得へ空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }

    /// テスト対象外の Mac 受領証公開を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func publishMacReceipt(
        _ receipt: ConnectionSessionMacImportReceipt,
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws {}

    /// テスト対象外の Mac 受領証取得へ空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    func downloadMacReceipts(
        for accountIdentifier: String
    ) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] { [] }

    /// 削除済みセッションID集合を返し、必要時はテスト側の再開まで待機します。
    ///
    /// 責務: 追従同期テストでの一時停止と削除マーカー返却を提供します。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        deletedQueryCallCount += 1
        if deletedQueryCallCount <= pauseDeletedQueryUpToCallCount {
            return await withCheckedContinuation { deletedQueryContinuation = $0 }
        }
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

    /// 削除マーカー照会が一時停止するまで待機します。
    ///
    /// 責務: 同期実行中への割り込み操作の同期点を揃えます。
    func waitForDeletedQueryPause(file: StaticString = #filePath, line: UInt = #line) async {
        await LocationRecordingBoundedWaiter.waitUntil("削除マーカー照会の停止", file: file, line: line) {
            isDeletedQueryPaused
        }
    }

    /// 一時停止中の削除マーカー照会を再開します。
    ///
    /// 責務: 保持している継続を `deletedIDs` で完了させます。
    func resumeDeletedQuery() {
        deletedQueryContinuation?.resume(returning: deletedIDs)
        deletedQueryContinuation = nil
    }
}
