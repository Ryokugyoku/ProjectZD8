/// アカウント削除時に接続履歴とRawログをまとめて消去します。
@MainActor
public protocol AccountConnectionSessionErasureRepository {
    /// 指定アカウントの接続履歴が参照している登録車両IDを重複なく返します。
    ///
    /// 責務: 車両キャッシュが既に消去済みでも、`vehicle_pid_capabilities` を漏れなく削除するために
    /// 接続セッションに紐付く車両IDを永続化先から収集します。
    /// - Parameter accountIdentifier: 収集対象のAppleアカウント識別子。
    /// - Returns: 接続履歴が参照している登録車両IDの一覧。
    /// - Throws: 永続化先から車両IDを取得できない場合の保存先エラー。
    func vehicleIDs(for accountIdentifier: String) throws -> [VehicleID]

    /// 指定アカウントの全接続セッションを削除します。
    ///
    /// 責務: 1件のアカウント識別子に属する接続履歴と子Rawログを削除済み状態へします。
    /// - Parameter accountIdentifier: 削除対象のAppleアカウント識別子。
    /// - Throws: 永続化済み運転データを完全に削除できない場合の保存先エラー。
    func deleteSessions(for accountIdentifier: String) throws
}
