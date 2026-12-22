import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `DrivingEnvironmentSnapshotRepository` のインメモリテストダブルです。
nonisolated final class DrivingEnvironmentSnapshotRepositoryFake: DrivingEnvironmentSnapshotRepository, @unchecked Sendable {
    /// 保存キーです。
    struct Key: Hashable, Sendable {
        let accountIdentifier: String
        let sessionID: ConnectionSessionID
    }

    /// 保存済みエントリです。
    struct StoredEntry: Equatable, Sendable {
        var snapshot: DrivingEnvironmentSnapshot
        var isPendingRemoteUpload: Bool
    }

    /// 保存呼び出しの記録です。
    struct SaveCall: Equatable, Sendable {
        let sessionID: ConnectionSessionID
        let accountIdentifier: String
        let isPendingRemoteUpload: Bool
    }

    private let lock = NSLock()
    private var storage: [Key: StoredEntry] = [:]
    private var pendingFetchByAccount: [String: [ConnectionSessionID]] = [:]
    private var endedWithoutSnapshotByAccount: [String: [ConnectionSessionID]] = [:]

    var snapshotLookupError: (any Error)?
    var saveError: (any Error)?
    var saveErrorBySessionID: [ConnectionSessionID: any Error] = [:]
    var deleteError: (any Error)?
    var pendingRemoteUploadError: (any Error)?
    var pendingFetchError: (any Error)?
    var endedWithoutSnapshotError: (any Error)?
    var markRemoteUploadedError: (any Error)?
    var onBeforeSave: (@Sendable (DrivingEnvironmentSnapshot, Bool) -> Void)?
    var onBeforeMarkRemoteUploaded: (@Sendable (ConnectionSessionID, String) -> Void)?

    private(set) var saveCalls: [SaveCall] = []
    private(set) var deleteCalls: [Key] = []
    private(set) var deleteAllAccounts: [String] = []
    private(set) var markRemoteUploadedCalls: [Key] = []

    /// 初期化します。
    ///
    /// 責務: 空のストレージと記録状態で初期化します。
    init() {}

    /// テストの事前状態としてスナップショットを投入します。
    ///
    /// 責務: 呼び出し履歴を増やさずに保存済みデータを準備します。
    func seed(_ snapshot: DrivingEnvironmentSnapshot, isPendingRemoteUpload: Bool) {
        let key = Key(accountIdentifier: snapshot.accountIdentifier, sessionID: snapshot.sessionID)
        lock.withLock {
            storage[key] = StoredEntry(snapshot: snapshot, isPendingRemoteUpload: isPendingRemoteUpload)
        }
    }

    /// テストの事前状態として未取得セッション ID 配列を設定します。
    ///
    /// 責務: `pendingFetchSessionIDs(for:)` の返却値を設定します。
    func setPendingFetchSessionIDs(_ ids: [ConnectionSessionID], for accountIdentifier: String) {
        lock.withLock {
            pendingFetchByAccount[accountIdentifier] = ids
        }
    }

    /// 現在の保存状態を取得します。
    ///
    /// 責務: テスト検証用に保存済みエントリを返します。
    func storedEntry(sessionID: ConnectionSessionID, accountIdentifier: String) -> StoredEntry? {
        let key = Key(accountIdentifier: accountIdentifier, sessionID: sessionID)
        return lock.withLock { storage[key] }
    }

    /// 保存済みスナップショットを返します。
    ///
    /// 責務: 照会エラーが設定されていれば投げ、そうでなければ保存済みスナップショットを返します。
    func snapshot(for sessionID: ConnectionSessionID, accountIdentifier: String) throws -> DrivingEnvironmentSnapshot? {
        try lock.withLock {
            if let snapshotLookupError { throw snapshotLookupError }
            return storage[Key(accountIdentifier: accountIdentifier, sessionID: sessionID)]?.snapshot
        }
    }

    /// 複数セッションの保存済みスナップショットを一括で返します。
    ///
    /// 責務: 照会エラーが設定されていれば投げ、そうでなければ存在するセッション分だけを辞書で返します。
    func snapshots(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String
    ) throws -> [ConnectionSessionID: DrivingEnvironmentSnapshot] {
        try lock.withLock {
            if let snapshotLookupError { throw snapshotLookupError }
            var result: [ConnectionSessionID: DrivingEnvironmentSnapshot] = [:]
            for sessionID in sessionIDs {
                if let snapshot = storage[Key(accountIdentifier: accountIdentifier, sessionID: sessionID)]?.snapshot {
                    result[sessionID] = snapshot
                }
            }
            return result
        }
    }

    /// 環境スナップショットを保存します。
    ///
    /// 責務: 保存前フック実行後に記録し、エラーがなければインメモリへ保存します。
    func save(_ snapshot: DrivingEnvironmentSnapshot, isPendingRemoteUpload: Bool) throws {
        let hook = lock.withLock { onBeforeSave }
        hook?(snapshot, isPendingRemoteUpload)
        try lock.withLock {
            saveCalls.append(
                SaveCall(
                    sessionID: snapshot.sessionID,
                    accountIdentifier: snapshot.accountIdentifier,
                    isPendingRemoteUpload: isPendingRemoteUpload
                )
            )
            if let sessionError = saveErrorBySessionID[snapshot.sessionID] { throw sessionError }
            if let saveError { throw saveError }
            let key = Key(accountIdentifier: snapshot.accountIdentifier, sessionID: snapshot.sessionID)
            storage[key] = StoredEntry(snapshot: snapshot, isPendingRemoteUpload: isPendingRemoteUpload)
        }
    }

    /// 指定セッションの環境スナップショットを削除します。
    ///
    /// 責務: 削除呼び出しを記録し、エラーがなければストレージから除去します。
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) throws {
        try lock.withLock {
            let key = Key(accountIdentifier: accountIdentifier, sessionID: sessionID)
            deleteCalls.append(key)
            if let deleteError { throw deleteError }
            storage.removeValue(forKey: key)
        }
    }

    /// 指定アカウントの全環境スナップショットを削除します。
    ///
    /// 責務: 全削除呼び出しを記録し、対象アカウントのエントリを除去します。
    func deleteAll(for accountIdentifier: String) throws {
        try lock.withLock {
            deleteAllAccounts.append(accountIdentifier)
            if let deleteError { throw deleteError }
            storage = storage.filter { $0.key.accountIdentifier != accountIdentifier }
        }
    }

    /// 環境データ取得待ちセッション一覧を返します。
    ///
    /// 責務: エラー設定時は送出し、そうでなければ事前設定された未取得セッション ID 列を返します。
    func pendingFetchSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        try lock.withLock {
            if let pendingFetchError { throw pendingFetchError }
            return pendingFetchByAccount[accountIdentifier] ?? []
        }
    }

    /// リモートアップロード保留中のセッション一覧を返します。
    ///
    /// 責務: 保留フラグが立っているセッション ID 列を返します。
    func pendingRemoteUploadSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        try lock.withLock {
            if let pendingRemoteUploadError { throw pendingRemoteUploadError }
            return storage.compactMap { key, entry in
                guard key.accountIdentifier == accountIdentifier, entry.isPendingRemoteUpload else { return nil }
                return key.sessionID
            }
        }
    }

    /// 指定セッションをアップロード済みとして記録します。
    ///
    /// 責務: フック実行後に呼び出しを記録し、エラーがなければ保留フラグを解除します。
    func markRemoteUploaded(sessionID: ConnectionSessionID, accountIdentifier: String) throws {
        let hook = lock.withLock { onBeforeMarkRemoteUploaded }
        hook?(sessionID, accountIdentifier)
        try lock.withLock {
            let key = Key(accountIdentifier: accountIdentifier, sessionID: sessionID)
            markRemoteUploadedCalls.append(key)
            if let markRemoteUploadedError { throw markRemoteUploadedError }
            if var entry = storage[key] {
                entry.isPendingRemoteUpload = false
                storage[key] = entry
            }
        }
    }

    /// 環境スナップショット未保存の終了済みセッション ID 一覧を設定します。
    ///
    /// 責務: `endedSessionIDsWithoutSnapshot(for:)` の返却値を設定します。
    func setEndedSessionIDsWithoutSnapshot(_ ids: [ConnectionSessionID], for accountIdentifier: String) {
        lock.withLock {
            endedWithoutSnapshotByAccount[accountIdentifier] = ids
        }
    }

    /// 環境スナップショット未保存の終了済みセッション一覧を返します。
    ///
    /// 責務: エラー設定時は送出し、そうでなければ事前設定済みまたは未保存分を返します。
    func endedSessionIDsWithoutSnapshot(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        try lock.withLock {
            if let endedWithoutSnapshotError { throw endedWithoutSnapshotError }
            let configured = endedWithoutSnapshotByAccount[accountIdentifier] ?? []
            return configured.filter { storage[Key(accountIdentifier: accountIdentifier, sessionID: $0)] == nil }
        }
    }
}
