import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 一括操作ユースケース単体テスト向けのローカル永続化 Fake です。
@MainActor
final class ExecuteConnectionSessionBatchOperationStorageFake:
    ConnectionSessionRepository,
    ConnectionSessionRawLogRepository,
    ConnectionSessionErasureRepository {
    /// セッション ID ごとに注入するローカル Raw 除去エラーです。
    var removeLocalErrorsByID: [ConnectionSessionID: any Error] = [:]
    /// セッション ID ごとに注入する停止確認保存エラーです。
    var stopReviewErrorsByID: [ConnectionSessionID: any Error] = [:]
    /// 物理削除されたセッション ID の実行順記録です。
    private(set) var deletedSessionIDs: [ConnectionSessionID] = []
    /// ローカル Raw 除去されたセッション ID の実行順記録です。
    private(set) var removedLocalSessionIDs: [ConnectionSessionID] = []
    /// 停止確認保存されたセッション ID の実行順記録です。
    private(set) var stopReviewedSessionIDs: [ConnectionSessionID] = []

    /// テスト対象外のセッション保存を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter session: 使用しないセッション。
    func save(_ session: ConnectionSession) throws {}

    /// テスト対象外のセッション一覧取得へ空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 空配列。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] { [] }

    /// ユーザー操作による停止確認結果を保存記録し、指定時はエラーを投げます。
    ///
    /// 責務: 停止確認一括実行の成功・部分失敗を再現します。
    /// - Parameter session: 確認対象の接続セッション。
    /// - Returns: 停止確認を反映したセッション。
    func saveUserInitiatedStopReview(_ session: ConnectionSession) throws -> ConnectionSession {
        if let error = stopReviewErrorsByID[session.id] {
            throw error
        }
        stopReviewedSessionIDs.append(session.id)
        var updated = session
        updated.stopReviewDecision = .userInitiated
        return updated
    }

    /// テスト対象外の Raw ログ取得へ空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter sessionID: 使用しないセッション ID。
    /// - Returns: 空配列。
    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] { [] }

    /// テスト対象外の車両別 Raw ログ取得へ空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameters:
    ///   - vehicleID: 使用しない車両 ID。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 空配列。
    func entries(
        for vehicleID: VehicleID,
        accountIdentifier: String
    ) throws -> [VehicleConnectionSessionRawLogEntry] {
        []
    }

    /// テスト対象外のアップロード完了記録を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameters:
    ///   - sessionID: 使用しないセッション ID。
    ///   - manifestDigest: 使用しない Manifest ダイジェスト。
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {}

    /// テスト対象外のアップロード失敗記録を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter sessionID: 使用しないセッション ID。
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {}

    /// テスト対象外の Mac 受領証記録を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameters:
    ///   - receipt: 使用しない受領証。
    ///   - sessionID: 使用しないセッション ID。
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}

    /// テスト対象外の検証済み転送取込を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    /// - Parameter transfer: 使用しない転送データ。
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}

    /// ローカル Raw エントリ除去を記録し、指定時はエラーを投げます。
    ///
    /// 責務: 容量解放一括実行の成功・部分失敗を再現します。
    /// - Parameter sessionID: 対象セッション ID。
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {
        if let error = removeLocalErrorsByID[sessionID] {
            throw error
        }
        removedLocalSessionIDs.append(sessionID)
    }

    /// ローカル物理削除を実行順に記録します。
    ///
    /// 責務: 全端末削除のローカル側呼び出し順序を検証可能にします。
    /// - Parameters:
    ///   - sessionID: 削除対象のセッション ID。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) throws {
        deletedSessionIDs.append(sessionID)
    }
}
