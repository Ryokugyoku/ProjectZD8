import ZD8Domain
/// アカウントに属するCloudKit車両カタログ、ローカルGRDB車両行、旧キャッシュを消去します。
@MainActor
protocol AccountVehicleDataErasurePort: AnyObject {
    /// CloudKitの車両カタログを削除します。
    ///
    /// 責務: 1件のアカウント識別子に属する車両カタログをCloudKitから削除済み状態へします。
    /// - Parameter accountIdentifier: 削除対象のAppleアカウント識別子。
    /// - Throws: CloudKit車両カタログを削除できない場合のエラー。
    func deleteAllVehicleData(for accountIdentifier: String) async throws

    /// 現在端末のGRDB（墓石含む）および旧キャッシュに保存された登録車両IDを返します。
    ///
    /// 責務: 1件のアカウント識別子に属するローカル車両データを車両ID群へ変換します。
    /// - Parameter accountIdentifier: 照会対象のAppleアカウント識別子。
    /// - Returns: 復元できた登録車両ID群。
    /// - Throws: ローカルDBが利用不能または読込に失敗した場合のエラー。
    func localVehicleIDs(for accountIdentifier: String) async throws -> [VehicleID]

    /// 現在端末のGRDB車両行（墓石含む）と旧キャッシュを削除します。
    ///
    /// 責務: 遠隔失効・アカウント削除時に1件のアカウントに属する端末内車両データを消去します。
    /// - Parameter accountIdentifier: 削除対象のAppleアカウント識別子。
    /// - Throws: ローカルDBが利用不能または削除に失敗した場合のエラー。
    func removeLocalVehicleCache(for accountIdentifier: String) async throws
}
