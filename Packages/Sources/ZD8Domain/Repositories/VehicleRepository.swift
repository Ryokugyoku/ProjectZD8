/// 登録車両をアカウントスコープ内で読み書きする能力です。
@MainActor
public protocol VehicleRepository {
    /// 指定アカウントの有効な登録車両（削除墓石を除く）を読み込みます。
    ///
    /// 責務: 1件のアカウントに属する現在の有効車両一覧を更新日時の新しい順で返します。
    /// - Parameter accountIdentifier: Appleアカウントのアプリ固有識別子。
    /// - Returns: 削除墓石を除き更新日時の新しい順に並ぶ登録車両。
    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile]

    /// 指定アカウントに属する削除墓石を含む全車両プロフィールを読み込みます。
    ///
    /// 責務: 端末間同期・アカウント消去のために削除墓石を含む全レコードを返します。
    /// - Parameter accountIdentifier: Appleアカウントのアプリ固有識別子。
    /// - Returns: 削除墓石を含む全車両プロフィール。
    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile]

    /// 指定アカウントへ車両プロフィールを保存します。
    ///
    /// 責務: 1件の車両プロフィールを同じアカウントスコープへ作成または更新します。
    /// - Parameters:
    ///   - vehicle: 保存する車両プロフィール。
    ///   - accountIdentifier: Appleアカウントのアプリ固有識別子。
    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws

    /// 指定アカウントの車両レコード集合を同期済み集合で置き換えます。
    ///
    /// 責務: 1件のアカウントに属する車両一覧（墓石含む）を1トランザクションで原子的に更新します。
    /// - Parameters:
    ///   - vehicles: 墓石を含む同期済み車両集合。
    ///   - accountIdentifier: Appleアカウントのアプリ固有識別子。
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws

    /// 指定アカウントから車両プロフィールを削除墓石として記録します。
    ///
    /// 責務: 指定IDの車両へ削除日時を設定して墓石保存します。対象が存在しない場合は `VehicleRepositoryError.notFound` を送出し、
    /// 既に削除済みの場合は冪等に成功します。
    /// - Parameters:
    ///   - id: 削除する車両ID。
    ///   - accountIdentifier: Appleアカウントのアプリ固有識別子。
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws

    /// 指定アカウントに属する車両レコード（墓石含む）をすべて物理削除します。
    ///
    /// 責務: アカウント削除や遠隔失効時に端末内の全車両データを消去します。
    /// - Parameter accountIdentifier: Appleアカウントのアプリ固有識別子。
    func deleteAllVehicles(for accountIdentifier: String) async throws
}
