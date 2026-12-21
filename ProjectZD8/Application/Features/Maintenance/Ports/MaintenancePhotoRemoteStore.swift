import Foundation
import ZD8Domain

/// 整備写真の画像を、記録とは別に遠隔へ保存する境界です。
@MainActor
protocol MaintenancePhotoRemoteStore {
    /// ids のうち遠隔にある写真の ID を返す。
    ///
    /// 責務: 画像を取得せずに、遠隔に存在する写真だけを知らせます。
    func existingPhotoIDs(among ids: Set<UUID>, for accountIdentifier: String) async throws -> Set<UUID>

    /// 写真1枚の画像を遠隔へ保存する(同じ ID は上書き)。
    ///
    /// 責務: 写真1枚の画像を、写真 ID をキーにして保存します。
    func uploadPhoto(_ photo: MaintenancePhoto, for accountIdentifier: String) async throws

    /// ids の画像を返す。遠隔に無い ID は結果に含めない(失敗にしない)。
    ///
    /// 責務: 指定した写真の画像を取得します。
    func photoData(for ids: Set<UUID>, accountIdentifier: String) async throws -> [UUID: Data]

    /// ids の写真を遠隔から消す。無い ID は成功として扱う。
    ///
    /// 責務: 指定した写真を遠隔から削除します。
    func deletePhotos(_ ids: Set<UUID>, for accountIdentifier: String) async throws
}
