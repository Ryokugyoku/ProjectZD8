import Foundation
@testable import ProjectZD8

/// `MaintenancePhotoRemoteStore` のメモリ上のフェイクです。呼び出しと引数を記録し、返り値と失敗を設定できます。
@MainActor
final class MaintenancePhotoRemoteStoreFake: MaintenancePhotoRemoteStore {
    /// 注入する失敗です。
    struct InjectedFailure: Error, Equatable {
        /// 失敗を起こしたポートの名前です。
        let port: String
    }

    /// 遠隔に保存されている画像です。
    var remotePhotos: [UUID: Data]
    /// `existingPhotoIDs` が受け取った ID の履歴です。
    private(set) var existenceChecks: [Set<UUID>] = []
    /// `uploadPhoto` が受け取った写真の履歴です。
    private(set) var uploadedPhotos: [MaintenancePhoto] = []
    /// `photoData` が受け取った ID の履歴です。
    private(set) var fetchRequests: [Set<UUID>] = []
    /// `deletePhotos` が受け取った ID の履歴です。
    private(set) var deleteRequests: [Set<UUID>] = []

    /// 設定すると `existingPhotoIDs` が投げます。
    var existenceError: InjectedFailure?
    /// 設定すると `uploadPhoto` が投げます。
    var uploadError: InjectedFailure?
    /// 設定すると `photoData` が投げます。
    var fetchError: InjectedFailure?
    /// 設定すると `deletePhotos` が投げます。
    var deleteError: InjectedFailure?

    /// 遠隔の初期の画像を固定します。
    ///
    /// 責務: テストの準備として、遠隔にある写真を設定します。
    /// - Parameter remotePhotos: 写真 ID と画像の対応。
    init(remotePhotos: [UUID: Data] = [:]) {
        self.remotePhotos = remotePhotos
    }

    /// ポートの呼び出しの総数です。
    var totalCallCount: Int {
        existenceChecks.count + uploadedPhotos.count + fetchRequests.count + deleteRequests.count
    }

    /// 遠隔にある ID を返します。
    ///
    /// 責務: 履歴を残し、`ids` のうち `remotePhotos` に在るものを返します。
    func existingPhotoIDs(among ids: Set<UUID>, for accountIdentifier: String) async throws -> Set<UUID> {
        existenceChecks.append(ids)
        if let existenceError { throw existenceError }
        return ids.intersection(remotePhotos.keys)
    }

    /// 写真を遠隔へ保存します。
    ///
    /// 責務: 履歴を残し、画像を `remotePhotos` へ上書き保存します。
    func uploadPhoto(_ photo: MaintenancePhoto, for accountIdentifier: String) async throws {
        uploadedPhotos.append(photo)
        if let uploadError { throw uploadError }
        remotePhotos[photo.id] = photo.data
    }

    /// 遠隔の画像を返します。
    ///
    /// 責務: 履歴を残し、遠隔に在る ID だけの画像を返します。
    func photoData(for ids: Set<UUID>, accountIdentifier: String) async throws -> [UUID: Data] {
        fetchRequests.append(ids)
        if let fetchError { throw fetchError }
        return remotePhotos.filter { ids.contains($0.key) }
    }

    /// 写真を遠隔から消します。
    ///
    /// 責務: 履歴を残し、`remotePhotos` から取り除きます(無くても成功)。
    func deletePhotos(_ ids: Set<UUID>, for accountIdentifier: String) async throws {
        deleteRequests.append(ids)
        if let deleteError { throw deleteError }
        for id in ids { remotePhotos.removeValue(forKey: id) }
    }
}
