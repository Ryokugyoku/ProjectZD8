import Foundation
import ZD8Domain

/// CloudKit等の遠隔車両カタログ取得結果と楽観ロック用変更タグです。
nonisolated struct VehicleRemoteCatalogSnapshot: Equatable, Sendable {
    /// 遠隔保存されている車両一覧（墓石を含む）です。
    let vehicles: [VehicleProfile]
    /// 取得時点の遠隔レコード変更タグです。未作成時は `nil` です。
    let changeTag: String?

    /// 遠隔車両カタログ取得結果を生成します。
    ///
    /// 責務: 取得した車両一覧と楽観ロック用変更タグを1つの値へまとめます。
    /// - Parameters:
    ///   - vehicles: 遠隔保存されている車両一覧。
    ///   - changeTag: 取得時点の変更タグ。未作成時は `nil`。
    init(vehicles: [VehicleProfile], changeTag: String? = nil) {
        self.vehicles = vehicles
        self.changeTag = changeTag
    }
}

/// 遠隔車両ストアの同期競合や操作失敗を表します。
nonisolated enum VehicleRemoteStoreError: Error, Equatable, Sendable {
    /// 取得時点と異なる変更タグがサーバー上に存在し、楽観ロックで保存が拒否されました。
    case conflict
}

/// CloudKitなどの端末間共有先へ車両カタログを読み書き・消去する能力です。
@MainActor
protocol VehicleRemoteStore {
    /// 指定アカウントの同期対象車両カタログ（墓石含む）を取得します。
    ///
    /// 責務: 1件のアカウントスコープから遠隔車両集合と変更タグを返します。
    /// - Parameter accountIdentifier: Appleアカウントのアプリ固有識別子。
    /// - Returns: 遠隔車両カタログと楽観ロック用変更タグ。
    /// - Throws: 遠隔読込または復号に失敗した場合のエラー。
    func fetchCatalog(for accountIdentifier: String) async throws -> VehicleRemoteCatalogSnapshot

    /// 指定アカウントの同期対象車両カタログを楽観ロック付きで保存します。
    ///
    /// 責務: 取得時の変更タグが一致する場合のみ遠隔車両カタログを更新し、他端末更新と競合した場合は `VehicleRemoteStoreError.conflict` を送出します。
    /// - Parameters:
    ///   - vehicles: 削除墓石を含む車両集合。
    ///   - expectedChangeTag: 取得時の変更タグ。新規作成時は `nil`。
    ///   - accountIdentifier: Appleアカウントのアプリ固有識別子。
    /// - Throws: 競合・アカウント削除済み・遠隔保存失敗のエラー。
    func saveCatalog(
        _ vehicles: [VehicleProfile],
        expectedChangeTag: String?,
        for accountIdentifier: String
    ) async throws

    /// 指定アカウントの遠隔車両カタログを削除します。
    ///
    /// 責務: アカウント削除時に遠隔の車両データを削除済み状態へします。
    /// - Parameter accountIdentifier: 削除対象のAppleアカウント識別子。
    /// - Throws: 遠隔削除に失敗した場合のエラー。
    func deleteAllVehicleData(for accountIdentifier: String) async throws
}
