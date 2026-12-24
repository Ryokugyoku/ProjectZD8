/// CloudKit Public DB 共通PIDマスタの型式別同期状態・ネガティブキャッシュを永続化する能力です。
@MainActor
public protocol PublicPIDMasterSyncStateRepository: Sendable {
    /// 指定車両型式コードの同期状態を取得します。
    ///
    /// 責務: 前回同期済み改訂番号、最終試行日時、バックオフ期限を返します。
    /// - Parameter vehicleModelCode: 正規化済みの車両型式コード。
    /// - Returns: 保存済み同期状態。未同期時は `nil`。
    /// - Throws: 永続読込に失敗した場合のエラー。
    func syncState(for vehicleModelCode: String) throws -> PublicPIDMasterSyncState?

    /// 車両型式コードごとの同期状態を登録または更新します。
    ///
    /// 責務: 連続正常 `revision` 境界・試行日時・エラー/バックオフ状態を永続化します。
    /// - Parameter state: 保存する同期状態。
    /// - Throws: 永続書込に失敗した場合のエラー。
    func upsertSyncState(_ state: PublicPIDMasterSyncState) throws
}
