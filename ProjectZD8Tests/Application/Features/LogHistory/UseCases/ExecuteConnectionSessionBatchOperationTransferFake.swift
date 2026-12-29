import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 一括操作ユースケース単体テスト向けの CloudKit 転送 Fake です。
@MainActor
final class ExecuteConnectionSessionBatchOperationTransferFake: ConnectionSessionTransferRepository {
    /// セッション ID ごとに `deleteSession` で投げるエラーです。
    var errorsBySessionID: [ConnectionSessionID: any Error] = [:]
    /// CloudKit 削除が完了したセッション ID の実行順記録です。
    private(set) var deletedSessionIDs: [ConnectionSessionID] = []

    /// テスト対象外のアップロードへ固定ダイジェストを返します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameters:
    ///   - package: 使用しない転送パッケージ。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 固定ダイジェスト文字列。
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        "digest"
    }

    /// テスト対象外の転送取得へ空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 空配列。
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] {
        []
    }

    /// テスト対象外の Mac 受領証公開を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameters:
    ///   - receipt: 使用しない受領証。
    ///   - sessionID: 使用しないセッション ID。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    func publishMacReceipt(
        _ receipt: ConnectionSessionMacImportReceipt,
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws {}

    /// テスト対象外の Mac 受領証取得へ空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 空配列。
    func downloadMacReceipts(
        for accountIdentifier: String
    ) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] {
        []
    }

    /// テスト対象外の削除マーカー取得へ空集合を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 空集合。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        []
    }

    /// CloudKit セッション削除を記録し、指定時はエラーを投げます。
    ///
    /// 責務: 一括削除の部分失敗・キャンセル・直列実行順を再現します。
    /// - Parameters:
    ///   - sessionID: 削除対象のセッション ID。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {
        if let error = errorsBySessionID[sessionID] {
            throw error
        }
        deletedSessionIDs.append(sessionID)
    }

    /// テスト対象外のアカウント全削除を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    func deleteAll(for accountIdentifier: String) async throws {}
}
