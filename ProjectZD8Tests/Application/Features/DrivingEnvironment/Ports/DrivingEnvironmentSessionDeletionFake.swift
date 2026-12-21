import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `DrivingEnvironmentSessionDeletionPort` のテストダブルです。
nonisolated final class DrivingEnvironmentSessionDeletionFake: DrivingEnvironmentSessionDeletionPort, @unchecked Sendable {
    private let lock = NSLock()
    private var deletedIDsByAccount: [String: Set<ConnectionSessionID>] = [:]
    private var activeDeletionAccounts: Set<String> = []
    private var _deletedLookupError: (any Error)?
    private var _onDeletedLookup: (@Sendable () -> Void)?

    /// 削除墓石照会時に送出するエラーです。
    var deletedLookupError: (any Error)? {
        get { lock.withLock { _deletedLookupError } }
        set { lock.withLock { _deletedLookupError = newValue } }
    }

    /// 削除墓石照会時に実行するフックです。
    var onDeletedLookup: (@Sendable () -> Void)? {
        get { lock.withLock { _onDeletedLookup } }
        set { lock.withLock { _onDeletedLookup = newValue } }
    }

    /// 初期化します。
    ///
    /// 責務: 削除済みセッション・削除中アカウントなしの状態を初期化します。
    init() {}

    /// 削除済みセッション集合を設定します。
    ///
    /// 責務: 指定アカウントの削除墓石にセッション ID を登録します。
    func setDeletedSessionIDs(_ ids: Set<ConnectionSessionID>, for accountIdentifier: String) {
        lock.withLock { deletedIDsByAccount[accountIdentifier] = ids }
    }

    /// アカウント削除・遠隔失効進行中フラグを設定します。
    ///
    /// 責務: 削除ゲート中または通常稼働中を切り替えます。
    func setAccountDeletionActive(_ active: Bool, for accountIdentifier: String) {
        lock.withLock {
            if active {
                activeDeletionAccounts.insert(accountIdentifier)
            } else {
                activeDeletionAccounts.remove(accountIdentifier)
            }
        }
    }

    /// 削除済みセッション ID 集合を返します。
    ///
    /// 責務: フックとエラー設定を評価し、対象アカウントの削除墓石集合を返します。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        let (hook, error, ids) = lock.withLock {
            (_onDeletedLookup, _deletedLookupError, deletedIDsByAccount[accountIdentifier] ?? [])
        }
        hook?()
        if let error {
            throw error
        }
        return ids
    }

    /// アカウント削除・遠隔失効が進行中かを返します。
    ///
    /// 責務: 対象アカウントが削除停止ゲート中かどうかを返します。
    func isAccountDeletionActive(for accountIdentifier: String) async -> Bool {
        lock.withLock { activeDeletionAccounts.contains(accountIdentifier) }
    }
}
