import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `DrivingEnvironmentRemoteStorePort` のテストダブルです。
@MainActor
final class DrivingEnvironmentRemoteStoreFake: DrivingEnvironmentRemoteStorePort {
    /// ストレージキーです。
    struct Key: Hashable {
        let accountIdentifier: String
        let sessionID: ConnectionSessionID
    }

    let saveGate = DrivingEnvironmentAsyncGate()
    let fetchGate = DrivingEnvironmentAsyncGate()
    /// 既存テスト互換用の保存ゲート別名です。
    var gate: DrivingEnvironmentAsyncGate { saveGate }
    private var storage: [Key: DrivingEnvironmentSnapshot] = [:]

    var saveError: (any Error)?
    var fetchError: (any Error)?
    var deleteError: (any Error)?
    var remoteSessionIDsError: (any Error)?
    var onBeforeSave: (@MainActor (DrivingEnvironmentSnapshot) -> Void)?
    var onBeforeRemoteSessionIDs: (@MainActor () -> Void)?
    var remoteSessionIDsOverride: [String: Set<ConnectionSessionID>] = [:]

    private(set) var savedSnapshots: [DrivingEnvironmentSnapshot] = []
    private(set) var fetchCalls: [Key] = []
    private(set) var deleteCalls: [Key] = []
    private(set) var deleteAllAccounts: [String] = []
    private(set) var remoteSessionIDsAccounts: [String] = []

    /// 初期化します。
    ///
    /// 責務: 空の遠隔ストアと記録状態で初期化します。
    init() {}

    /// テストの事前状態として遠隔スナップショットを投入します。
    ///
    /// 責務: CloudKit 既取得状態の再現用にスナップショットを配置します。
    func seed(_ snapshot: DrivingEnvironmentSnapshot) {
        storage[Key(accountIdentifier: snapshot.accountIdentifier, sessionID: snapshot.sessionID)] = snapshot
    }

    /// 遠隔保存済みスナップショットを参照します。
    ///
    /// 責務: 保存結果の検証用に現在の保存内容を返します。
    func storedSnapshot(sessionID: ConnectionSessionID, accountIdentifier: String) -> DrivingEnvironmentSnapshot? {
        storage[Key(accountIdentifier: accountIdentifier, sessionID: sessionID)]
    }

    /// スナップショットを遠隔ストアへ保存します。
    ///
    /// 責務: ゲート待機・保存前フック後に記録し、エラーがなければ遠隔ストレージへ保存します。
    func save(_ snapshot: DrivingEnvironmentSnapshot) async throws {
        try await saveGate.waitIfHeld()
        onBeforeSave?(snapshot)
        savedSnapshots.append(snapshot)
        if let saveError { throw saveError }
        storage[Key(accountIdentifier: snapshot.accountIdentifier, sessionID: snapshot.sessionID)] = snapshot
    }

    /// 指定セッションのスナップショットを遠隔ストアから取得します。
    ///
    /// 責務: 取得呼び出しを記録し、設定済みのエラーまたは遠隔スナップショットを返します。
    func fetch(sessionID: ConnectionSessionID, accountIdentifier: String) async throws -> DrivingEnvironmentSnapshot? {
        let key = Key(accountIdentifier: accountIdentifier, sessionID: sessionID)
        fetchCalls.append(key)
        try await fetchGate.waitIfHeld()
        if let fetchError { throw fetchError }
        return storage[key]
    }

    /// 指定セッションのスナップショットを削除します。
    ///
    /// 責務: 削除呼び出しを記録し、遠隔ストレージから対象を除去します。
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) async throws {
        let key = Key(accountIdentifier: accountIdentifier, sessionID: sessionID)
        deleteCalls.append(key)
        if let deleteError { throw deleteError }
        storage.removeValue(forKey: key)
    }

    /// 指定アカウントの全スナップショットを削除します。
    ///
    /// 責務: 全削除呼び出しを記録し、対象アカウントの遠隔レコードを除去します。
    func deleteAll(for accountIdentifier: String) async throws {
        deleteAllAccounts.append(accountIdentifier)
        if let deleteError { throw deleteError }
        storage = storage.filter { $0.key.accountIdentifier != accountIdentifier }
    }

    /// 指定アカウントで遠隔ストアに存在するセッション識別子集合を返します。
    ///
    /// 責務: 呼び出し記録・フック・エラー注入の後、オーバーライド値または保存済みスナップショットのセッション ID 集合を返します。
    func remoteSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        remoteSessionIDsAccounts.append(accountIdentifier)
        onBeforeRemoteSessionIDs?()
        if let remoteSessionIDsError { throw remoteSessionIDsError }
        if let overridden = remoteSessionIDsOverride[accountIdentifier] {
            return overridden
        }
        return Set(storage.keys.compactMap { $0.accountIdentifier == accountIdentifier ? $0.sessionID : nil })
    }
}
