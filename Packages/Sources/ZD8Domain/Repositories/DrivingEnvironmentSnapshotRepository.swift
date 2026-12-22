import Foundation

/// 走行セッションの環境スナップショットを永続化する契約です。
nonisolated public protocol DrivingEnvironmentSnapshotRepository: Sendable {
    /// 指定したセッション・アカウントの環境スナップショットを返します。
    ///
    /// 責務: 永続化済みのスナップショットと配下のサンプルを復元します。未保存の場合は `nil` を返します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 保存済みスナップショット。無ければ `nil`。
    func snapshot(for sessionID: ConnectionSessionID, accountIdentifier: String) throws -> DrivingEnvironmentSnapshot?

    /// 複数セッションの環境スナップショットを一括で返します。
    ///
    /// 責務: 指定アカウントに属する複数セッションの環境スナップショットと配下サンプルを一括復元します。
    /// - Parameters:
    ///   - sessionIDs: 取得対象の接続セッション識別子配列。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: セッション識別子をキーとした保存済みスナップショット辞書（未保存セッションは含みません）。
    nonisolated func snapshots(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String
    ) throws -> [ConnectionSessionID: DrivingEnvironmentSnapshot]

    /// 環境スナップショットを保存します。
    ///
    /// 責務: スナップショットと配下のサンプルを原子的に保存し、リモートアップロード保留状態を記録します。
    /// - Parameters:
    ///   - snapshot: 保存する環境スナップショット。
    ///   - isPendingRemoteUpload: CloudKit へのアップロード待ち状態にする場合は `true`。
    func save(_ snapshot: DrivingEnvironmentSnapshot, isPendingRemoteUpload: Bool) throws

    /// 指定したセッション・アカウントの環境スナップショットを削除します。
    ///
    /// 責務: 単一セッションに紐づく環境データをローカル永続化先から消去します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) throws

    /// 指定したアカウントに紐づく全環境スナップショットを削除します。
    ///
    /// 責務: アカウント削除やサインアウト時にアカウント配下の環境データをすべて消去します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    func deleteAll(for accountIdentifier: String) throws

    /// 環境データ取得待ちのセッション識別子一覧を返します。
    ///
    /// 責務: 終了済みかつ位置サンプルを保持し、環境スナップショットが未保存のセッションを列挙します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    /// - Returns: 取得待ちのセッション識別子配列。
    func pendingFetchSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID]

    /// リモートアップロード保留中のセッション識別子一覧を返します。
    ///
    /// 責務: ローカル保存済みでクラウド同期が未完了のセッションを列挙します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    /// - Returns: アップロード待ちのセッション識別子配列。
    func pendingRemoteUploadSessionIDs(for accountIdentifier: String) throws -> [ConnectionSessionID]

    /// 指定したセッションをリモートアップロード済みとして記録します。
    ///
    /// 責務: クラウド同期完了後にアップロード保留状態を解除します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    func markRemoteUploaded(sessionID: ConnectionSessionID, accountIdentifier: String) throws

    /// 終了済みかつローカル環境スナップショットをまだ保持していないセッション識別子一覧を返します。
    ///
    /// 責務: 位置軌跡の有無を問わず、CloudKit からのダウンロード候補となる終了済みセッションを列挙します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    /// - Returns: 環境スナップショット未保存の終了済みセッション識別子配列。
    func endedSessionIDsWithoutSnapshot(for accountIdentifier: String) throws -> [ConnectionSessionID]
}
