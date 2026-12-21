import Foundation
import ZD8Domain

/// 走行環境取得時に削除済みセッションおよびアカウント削除・遠隔失効状態を照会するポートです。
nonisolated protocol DrivingEnvironmentSessionDeletionPort: Sendable {
    /// 全端末間で削除済み（墓石記録済み）のセッション識別子集合を返します。
    ///
    /// 責務: 削除済みセッションに対する気象データの再取得や再アップロードを防ぐため削除墓石集合を取得します。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: 削除済みセッション識別子の集合。
    /// - Throws: 照会失敗時のエラーまたは `CancellationError`。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID>

    /// 指定アカウントでアカウント削除または遠隔失効が進行中かどうかを返します。
    ///
    /// 責務: 削除・失効中の新規取得およびローカル／遠隔への書込みを抑止する判定を提供します。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: アカウント削除または遠隔失効が進行中の場合は `true`。
    func isAccountDeletionActive(for accountIdentifier: String) async -> Bool
}
