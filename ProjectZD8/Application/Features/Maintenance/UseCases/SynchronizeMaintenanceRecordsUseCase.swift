import Foundation
import ZD8Domain

/// ローカルと CloudKit の車両別整備記録を最終更新日時で双方向統合します。
@MainActor
struct SynchronizeMaintenanceRecordsUseCase {
    /// 楽観ロック競合時の最大再試行回数です。
    private static let maxConflictRetryCount = 3

    /// 端末内の GRDB 整備保存先です。
    private let localRepository: any MaintenanceRecordRepository
    /// 端末間で共有する遠隔保存先です。
    private let remoteStore: any MaintenanceRemoteStore
    /// 写真の画像を遠隔へ同期する処理です。
    private let photoSynchronizer: MaintenancePhotoSynchronizer
    /// 同期の直前にアカウントの削除済みの印を確認する処理です。印があれば投げ、未設定なら確認しません。
    private let accountDeletionCheck: (@MainActor (String) async throws -> Void)?

    /// ローカル保存先と遠隔保存先を注入します。
    ///
    /// 責務: 整備記録の双方向同期に必要な2つの境界を固定します。
    /// - Parameters:
    ///   - localRepository: GRDB などの端末内保存先。
    ///   - remoteStore: CloudKit などの端末間共有先。
    ///   - photoStore: 写真の画像を記録とは別に保存する遠隔の境界。
    ///   - accountDeletionCheck: 同期の直前に削除済みの印を確認する処理。省略時は確認しません。
    init(
        localRepository: any MaintenanceRecordRepository,
        remoteStore: any MaintenanceRemoteStore,
        photoStore: any MaintenancePhotoRemoteStore,
        accountDeletionCheck: (@MainActor (String) async throws -> Void)? = nil
    ) {
        self.accountDeletionCheck = accountDeletionCheck
        self.localRepository = localRepository
        self.remoteStore = remoteStore
        photoSynchronizer = MaintenancePhotoSynchronizer(photoStore: photoStore)
    }

    /// ローカルと遠隔の記録を統合して両方へ同一集合を保存します。
    ///
    /// 責務: 遠隔カタログ確定後にのみ不要写真を物理削除し、楽観ロック競合時は最新状態で再試行した上で削除墓石を除く整備記録を返します。
    /// - Parameter accountIdentifier: 同期対象の Apple アカウント識別子。
    /// - Returns: 削除墓石を除き実施日時の新しい順に並べた整備記録。
    /// - Throws: ローカルまたは遠隔の読書きに失敗した場合、競合再試行超過、または削除済み確認失敗時のエラー。
    func execute(accountIdentifier: String) async throws -> [MaintenanceRecord] {
        for attempt in 0..<Self.maxConflictRetryCount {
            try Task.checkCancellation()
            do {
                return try await synchronizeOnce(for: accountIdentifier)
            } catch MaintenanceRemoteStoreError.conflict where attempt + 1 < Self.maxConflictRetryCount {
                continue
            }
        }
        throw MaintenanceRemoteStoreError.conflict
    }

    /// 1回分の双方向マージ・写真アップロード・楽観ロック遠隔保存・不要写真削除・ローカル反映を実行します。
    ///
    /// 責務: 「写真補完・アップロード → 遠隔カタログ確定保存 → 不要写真物理削除 → ローカル保存」の安全な順序を保証します。
    private func synchronizeOnce(for accountIdentifier: String) async throws -> [MaintenanceRecord] {
        try Task.checkCancellation()
        try await accountDeletionCheck?(accountIdentifier)
        try Task.checkCancellation()
        let remoteSnapshot = try await remoteStore.fetchCatalog(for: accountIdentifier)
        try Task.checkCancellation()
        let local = try await localRepository.records(for: accountIdentifier)
        try Task.checkCancellation()
        let merged = Self.merge(local: local, remote: remoteSnapshot.records)
        let prepared = try await photoSynchronizer.prepareAndUploadPhotos(
            merged: merged,
            local: local,
            remote: remoteSnapshot.records,
            accountIdentifier: accountIdentifier
        )
        let catalogRecords = Self.strippingImages(prepared.records)
        if Self.shouldSaveRemote(catalogRecords: catalogRecords, remoteSnapshot: remoteSnapshot) {
            try Task.checkCancellation()
            try await remoteStore.saveCatalog(
                catalogRecords,
                expectedChangeTag: remoteSnapshot.changeTag,
                for: accountIdentifier
            )
            try Task.checkCancellation()
        }
        try await photoSynchronizer.deleteObsoletePhotos(prepared.obsoletePhotoIDs, for: accountIdentifier)
        try Task.checkCancellation()
        try await localRepository.replaceAll(prepared.records, for: accountIdentifier)
        return prepared.records
            .filter { $0.deletedAt == nil }
            .sorted { $0.performedAt > $1.performedAt }
    }

    /// 画像剥離済みカタログ配列と遠隔スナップショットを比較し、遠隔へ保存すべきかを判定します。
    ///
    /// 責務: 画像バイトの差異による誤判定を防ぎ、未変更時の不要な CloudKit 更新を抑止します。
    private static func shouldSaveRemote(
        catalogRecords: [MaintenanceRecord],
        remoteSnapshot: MaintenanceRemoteCatalogSnapshot
    ) -> Bool {
        if remoteSnapshot.changeTag == nil {
            return !catalogRecords.isEmpty
        }
        return catalogRecords != remoteSnapshot.records
    }

    /// 全写真の画像を空にします。
    ///
    /// 責務: カタログには写真の説明と ID だけを残します。
    private static func strippingImages(_ records: [MaintenanceRecord]) -> [MaintenanceRecord] {
        records.map { record in
            var copy = record
            copy.photos = record.photos.map {
                MaintenancePhoto(id: $0.id, data: Data(), caption: $0.caption, capturedAt: $0.capturedAt)
            }
            return copy
        }
    }

    /// 同一IDの新しい更新だけを採用して同期集合を作成します。
    ///
    /// 責務: 2つの整備集合を更新日時基準の決定的な1集合へ統合します。
    /// - Parameters:
    ///   - local: 端末内の整備集合。
    ///   - remote: 遠隔保存された整備集合。
    /// - Returns: 記録IDが重複しない同期対象集合。
    static func merge(local: [MaintenanceRecord], remote: [MaintenanceRecord]) -> [MaintenanceRecord] {
        var byID = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        for record in local {
            guard let current = byID[record.id] else {
                byID[record.id] = record
                continue
            }
            if record.updatedAt >= current.updatedAt {
                byID[record.id] = record
            }
        }
        return byID.values.sorted { lhs, rhs in
            if lhs.updatedAt == rhs.updatedAt {
                return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
            }
            return lhs.updatedAt > rhs.updatedAt
        }
    }
}
