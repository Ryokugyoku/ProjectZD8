import Foundation

/// 整備記録の写真の画像を、記録とは別に遠隔へ同期します。
///
/// 画像の取得・アップロード・削除の手順を `SynchronizeMaintenanceRecordsUseCase` から分けて持ちます。
@MainActor
struct MaintenancePhotoSynchronizer {
    /// 写真の画像を保存する遠隔の境界です。
    private let photoStore: any MaintenancePhotoRemoteStore

    /// 遠隔の写真保存先を固定します。
    ///
    /// 責務: 写真同期が使う唯一の境界を保持します。
    /// - Parameter photoStore: 写真の画像を保存する遠隔の境界。
    init(photoStore: any MaintenancePhotoRemoteStore) {
        self.photoStore = photoStore
    }

    /// 統合済みの記録の写真へ画像を埋め、遠隔の写真を過不足なく揃えます。
    ///
    /// 責務: 手元の画像の収集・不足分の取得・未アップロード分の保存・不要な写真の削除を順に行います。
    /// - Parameters:
    ///   - merged: 統合済みの記録。
    ///   - local: 統合前の端末内の記録。
    ///   - remote: 統合前のカタログの記録。
    ///   - accountIdentifier: 対象アカウント。
    /// - Returns: 削除済みの記録の写真を空にし、取得できた画像を埋めた記録。
    /// - Throws: 写真の境界が投げたエラー。
    func synchronize(
        merged: [MaintenanceRecord],
        local: [MaintenanceRecord],
        remote: [MaintenanceRecord],
        accountIdentifier: String
    ) async throws -> [MaintenanceRecord] {
        let cleared = Self.clearingDeletedRecordPhotos(merged)
        var available = Self.availableImages(local: local, remote: remote)
        let livePhotoIDs = Set(Self.livePhotos(in: cleared).map(\.id))
        let missing = livePhotoIDs.subtracting(available.keys)
        if !missing.isEmpty {
            let fetched = try await photoStore.photoData(for: missing, accountIdentifier: accountIdentifier)
            available.merge(fetched.filter { !$0.value.isEmpty }) { current, _ in current }
        }
        let filled = Self.fillingImages(available, into: cleared)
        try await upload(Self.livePhotos(in: filled), excluding: Self.emptyCatalogPhotoIDs(remote), accountIdentifier)
        let obsolete = Self.photoIDs(in: local + remote).subtracting(livePhotoIDs)
        if !obsolete.isEmpty {
            try await photoStore.deletePhotos(obsolete, for: accountIdentifier)
        }
        return filled
    }

    /// 画像があり、アップロード済みとみなせない写真のうち、遠隔に無いものを保存します。
    ///
    /// 責務: 候補を絞り、`existingPhotoIDs` で確かめた上で遠隔に無い写真だけをアップロードします。
    private func upload(_ livePhotos: [MaintenancePhoto], excluding uploaded: Set<UUID>, _ accountIdentifier: String) async throws {
        let candidates = livePhotos.filter { $0.hasImageData && !uploaded.contains($0.id) }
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

    /// カタログに「画像が空の写真」として載っている写真 ID を返します。アップロード済みとみなします。
    private static func emptyCatalogPhotoIDs(_ remote: [MaintenanceRecord]) -> Set<UUID> {
        Set(remote.flatMap(\.photos).filter { !$0.hasImageData }.map(\.id))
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
