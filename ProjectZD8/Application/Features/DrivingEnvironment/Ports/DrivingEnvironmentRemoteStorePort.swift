import Foundation

/// 走行環境の観測スナップショットを CloudKit 等の遠隔ストアへ保存・取得・削除する境界です。
@MainActor
protocol DrivingEnvironmentRemoteStorePort: Sendable {
    /// 走行環境スナップショットを遠隔ストアへ保存します。
    ///
    /// 責務: 1 セッション分の環境スナップショットをアカウントスコープで遠隔保存先へ上書き保存します。
    /// - Parameter snapshot: 保存する走行環境スナップショット。
    /// - Throws: 符号化・整合性・一時ファイル操作・遠隔保存に失敗した場合のエラー。
    func save(_ snapshot: DrivingEnvironmentSnapshot) async throws

    /// 指定セッション・アカウントの走行環境スナップショットを遠隔ストアから取得します。
    ///
    /// 責務: 遠隔レコードの所有権・形式版・SHA-256 ダイジェストを検証し、正当なスナップショットだけを復元します。
    /// - Parameters:
    ///   - sessionID: 取得対象の接続セッション識別子。
    ///   - accountIdentifier: 取得対象の Apple アカウント識別子。
    /// - Returns: 検証済みの走行環境スナップショット。レコードが存在しない場合は `nil`。
    /// - Throws: 整合性検証や復号に失敗した場合のエラー、または遠隔取得エラー。
    func fetch(sessionID: ConnectionSessionID, accountIdentifier: String) async throws -> DrivingEnvironmentSnapshot?

    /// 指定セッション・アカウントの走行環境スナップショットを遠隔ストアから削除します。
    ///
    /// 責務: 該当レコードが存在すれば削除し、存在しない場合も冪等に成功として扱います。
    /// - Parameters:
    ///   - sessionID: 削除対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウントの識別子。
    /// - Throws: レコード不在以外の遠隔削除エラー。
    func delete(sessionID: ConnectionSessionID, accountIdentifier: String) async throws

    /// 指定アカウントに紐づく全走行環境スナップショットを遠隔ストアから削除します。
    ///
    /// 責務: アカウント削除や全データ消去時に、所有アカウントの環境レコードをすべて削除します。
    /// - Parameter accountIdentifier: 削除対象の Apple アカウント識別子。
    /// - Throws: 遠隔検索または削除に失敗した場合のエラー。
    func deleteAll(for accountIdentifier: String) async throws
}
