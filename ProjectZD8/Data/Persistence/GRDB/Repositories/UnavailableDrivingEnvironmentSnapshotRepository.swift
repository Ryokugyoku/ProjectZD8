import Foundation
import ZD8Domain

/// 走行環境スナップショットの保存先 DB を準備できない場合に明示的失敗を返します。
nonisolated struct UnavailableDrivingEnvironmentSnapshotRepository: DrivingEnvironmentSnapshotRepository {
    /// 利用不能境界を生成します。
    ///
    /// 責務: 永続化不能状態を表す Repository を構築します。
    init() {}

    /// 常に読取失敗を通知します。
    ///
    /// 責務: スナップショット読取を利用不能エラーへ変換し、未保存として扱いません。
    /// - Parameters:
    ///   - sessionID: 使用しない接続セッション識別子。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 正常終了しません。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    func snapshot(for sessionID: ConnectionSessionID, accountIdentifier: String) throws -> DrivingEnvironmentSnapshot? {
        throw DrivingEnvironmentError.persistenceUnavailable
    }

    /// 常に読取失敗を通知します。
    ///
    /// 責務: 複数セッションスナップショット一括読取を利用不能エラーへ変換し、空辞書として扱いません。
    /// - Parameters:
    ///   - sessionIDs: 使用しない接続セッション識別子配列。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 正常終了しません。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    nonisolated func snapshots(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String
    ) throws -> [ConnectionSessionID: DrivingEnvironmentSnapshot] {
        throw DrivingEnvironmentError.persistenceUnavailable
    }

    /// 常に保存失敗を通知します。
    ///
    /// 責務: スナップショット保存を利用不能エラーへ変換し、成功として扱いません。
    /// - Parameters:
    ///   - snapshot: 使用しない環境スナップショット。
    ///   - isPendingRemoteUpload: 使用しないアップロード保留フラグ。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    func save(_ snapshot: DrivingEnvironmentSnapshot, isPendingRemoteUpload: Bool) throws {
        throw DrivingEnvironmentError.persistenceUnavailable
    }

    /// 常に削除失敗を通知します。
    ///
    /// 責務: 単一セッションの環境データ削除を利用不能エラーへ変換し、成功として扱いません。
    /// - Parameters:
    ///   - sessionID: 使用しない接続セッション識別子。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) throws {
        throw DrivingEnvironmentError.persistenceUnavailable
    }

    /// 常に削除失敗を通知します。
    ///
    /// 責務: アカウント配下の全環境データ削除を利用不能エラーへ変換し、成功として扱いません。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    func deleteAll(for accountIdentifier: String) throws {
        throw DrivingEnvironmentError.persistenceUnavailable
    }

    /// 常に読取失敗を通知します。
    ///
    /// 責務: 取得待ちセッション列挙を利用不能エラーへ変換し、空配列として扱いません。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 正常終了しません。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    func pendingFetchSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        throw DrivingEnvironmentError.persistenceUnavailable
    }

    /// 常に読取失敗を通知します。
    ///
    /// 責務: アップロード保留セッション列挙を利用不能エラーへ変換し、空配列として扱いません。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 正常終了しません。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    func pendingRemoteUploadSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        throw DrivingEnvironmentError.persistenceUnavailable
    }

    /// 常に更新失敗を通知します。
    ///
    /// 責務: リモートアップロード完了記録を利用不能エラーへ変換し、成功として扱いません。
    /// - Parameters:
    ///   - sessionID: 使用しない接続セッション識別子。
    ///   - accountIdentifier: 使用しないアカウント識別子。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    func markRemoteUploaded(sessionID: ConnectionSessionID, accountIdentifier: String) throws {
        throw DrivingEnvironmentError.persistenceUnavailable
    }

    /// 常に読取失敗を通知します。
    ///
    /// 責務: 未保持終了済みセッション列挙を利用不能エラーへ変換し、空配列として扱いません。
    /// - Parameter accountIdentifier: 使用しないアカウント識別子。
    /// - Returns: 正常終了しません。
    /// - Throws: 常に `DrivingEnvironmentError.persistenceUnavailable`。
    func endedSessionIDsWithoutSnapshot(for accountIdentifier: String) throws -> [ConnectionSessionID] {
        throw DrivingEnvironmentError.persistenceUnavailable
    }
}
