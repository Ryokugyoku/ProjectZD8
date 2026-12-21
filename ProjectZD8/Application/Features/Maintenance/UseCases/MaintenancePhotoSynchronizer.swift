import Foundation
import ZD8Domain

/// 整備記録の写真の画像を、記録とは別に遠隔へ同期します。
///
/// カタログ確定前の画像取得・欠損アップロードと、カタログ確定後の不要写真削除を分離して提供します。
@MainActor
struct MaintenancePhotoSynchronizer {
    /// カタログ保存前に準備した記録と、カタログ確定後に削除すべき写真 ID 集合です。
    struct PreparedPhotos {
        /// 削除済みの記録の写真を空にし、取得できた画像を埋めた整備記録一覧です。
        let records: [MaintenanceRecord]
        /// カタログ確定後に遠隔から削除する不要な写真 ID 集合です。
        let obsoletePhotoIDs: Set<UUID>
    }

    /// 写真の画像を保存する遠隔の境界です。
    private let photoStore: any MaintenancePhotoRemoteStore

    /// 遠隔の写真保存先を固定します。
    ///
    /// 責務: 写真同期が使う唯一の境界を保持します。
    /// - Parameter photoStore: 写真の画像を保存する遠隔の境界。
    init(photoStore: any MaintenancePhotoRemoteStore) {
        self.photoStore = photoStore
    }

    /// 統合済み記録への画像補完と、遠隔に不足している生存写真のアップロードを実行します。
    ///
    /// 責務: カタログ確定前に実行できるよう、物理削除は行わずに画像補完・欠損写真再アップロード・削除候補抽出のみを行います。
    /// - Parameters:
    ///   - merged: 統合済みの記録。
    ///   - local: 統合前の端末内の記録。
    ///   - remote: 統合前のカタログの記録。
    ///   - accountIdentifier: 対象アカウント。
    /// - Returns: 画像補完済みの記録と、カタログ確定後に削除すべき不要写真 ID 集合。
    /// - Throws: 写真の境界が投げたエラー。
    func prepareAndUploadPhotos(
        merged: [MaintenanceRecord],
        local: [MaintenanceRecord],
        remote: [MaintenanceRecord],
        accountIdentifier: String
    ) async throws -> PreparedPhotos {
        let cleared = Self.clearingDeletedRecordPhotos(merged)
        var available = Self.availableImages(local: local, remote: remote)
        let livePhotoIDs = Set(Self.livePhotos(in: cleared).map(\.id))
        let missing = livePhotoIDs.subtracting(available.keys)
        if !missing.isEmpty {
            let fetched = try await photoStore.photoData(for: missing, accountIdentifier: accountIdentifier)
            available.merge(fetched.filter { !$0.value.isEmpty }) { current, _ in current }
        }
        let filled = Self.fillingImages(available, into: cleared)
        try await uploadMissingLivePhotos(Self.livePhotos(in: filled), for: accountIdentifier)
        let obsolete = Self.photoIDs(in: local + remote).subtracting(livePhotoIDs)
        return PreparedPhotos(records: filled, obsoletePhotoIDs: obsolete)
    }

    /// カタログ確定後に、不要となった写真レコードを遠隔から物理削除します。
    ///
    /// 責務: 遠隔カタログの確定後にのみ孤立写真を削除し、保存失敗時の写真永久消失を防ぎます。
    /// - Parameters:
    ///   - obsoletePhotoIDs: 削除対象の写真 ID 集合。
    ///   - accountIdentifier: 対象アカウント。
    /// - Throws: 写真の削除に失敗した場合のエラー。
    func deleteObsoletePhotos(_ obsoletePhotoIDs: Set<UUID>, for accountIdentifier: String) async throws {
        guard !obsoletePhotoIDs.isEmpty else { return }
        try await photoStore.deletePhotos(obsoletePhotoIDs, for: accountIdentifier)
    }

    /// 実画像を持つ生存写真を対象に遠隔の存在を照会し、クラウド上で欠損している写真をアップロードします。
    ///
    /// 責務: 遠隔カタログにメタデータが残っていても実レコードが欠損している写真を自動で再アップロードします。
    private func uploadMissingLivePhotos(_ livePhotos: [MaintenancePhoto], for accountIdentifier: String) async throws {
        let candidates = livePhotos.filter(\.hasImageData)
        guard !candidates.isEmpty else { return }
        let existing = try await photoStore.existingPhotoIDs(among: Set(candidates.map(\.id)), for: accountIdentifier)
        for photo in candidates where !existing.contains(photo.id) {
            try await photoStore.uploadPhoto(photo, for: accountIdentifier)
        }
    }

    /// 削除済みの記録の写真を空にします。
    ///
    /// 責務: 墓石になった記録が写真を持ち続けないようにします。
    private static func clearingDeletedRecordPhotos(_ records: [MaintenanceRecord]) -> [MaintenanceRecord] {
        records.map { record in
            var copy = record
            if copy.deletedAt != nil {
                copy.photos = []
            }
            return copy
        }
    }

    /// 手元にある画像を写真 ID ごとに集めます。端末内を優先します。
    ///
    /// 責務: 端末内とカタログの全記録の写真のうち、画像が空でないものを返します。
    private static func availableImages(local: [MaintenanceRecord], remote: [MaintenanceRecord]) -> [UUID: Data] {
        var result: [UUID: Data] = [:]
        for photo in (remote + local).flatMap(\.photos) where photo.hasImageData {
            result[photo.id] = photo.data
        }
        return result
    }

    /// 削除済みでない記録の写真を返します。
    private static func livePhotos(in records: [MaintenanceRecord]) -> [MaintenancePhoto] {
        records.filter { $0.deletedAt == nil }.flatMap(\.photos)
    }

    /// 記録の写真 ID をすべて集めます。
    private static func photoIDs(in records: [MaintenanceRecord]) -> Set<UUID> {
        Set(records.flatMap(\.photos).map(\.id))
    }

    /// 写真へ、手元(端末内を優先)または取得した画像を埋めます。
    ///
    /// 責務: 画像が見つからない写真は、持っている画像(空を含む)のまま残します。
    private static func fillingImages(_ images: [UUID: Data], into records: [MaintenanceRecord]) -> [MaintenanceRecord] {
        records.map { record in
            var copy = record
            copy.photos = record.photos.map { photo in
                guard let data = images[photo.id] else { return photo }
                return MaintenancePhoto(id: photo.id, data: data, caption: photo.caption, capturedAt: photo.capturedAt)
            }
            return copy
        }
    }
}
