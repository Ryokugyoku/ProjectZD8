import Foundation
import ZD8Domain

/// 車両削除に伴う整備記録・PID設定・アカウント車両データのカスケード削除アダプターを生成します。
@MainActor
enum VehicleCascadeDeletionAdapters {
    /// 車両削除時に整備記録と写真を安全な順序で削除するアダプターを生成します。
    ///
    /// 責務: 「リモート＋ローカル統合 → カタログ確定保存 → 写真物理削除 → ローカル反映」の順序を保証します。
    /// - Parameters:
    ///   - localRepository: GRDB 等の端末内整備保存先。
    ///   - remoteStore: CloudKit 等の遠隔整備カタログ保存先。
    ///   - photoStore: CloudKit 等の遠隔整備写真保存先。
    ///   - accountDeletionCheck: 実行直前にアカウント削除済みの印を確認する処理。
    /// - Returns: 整備記録カスケード削除ポート実装。
    static func makeMaintenanceDeletion(
        localRepository: any MaintenanceRecordRepository,
        remoteStore: any MaintenanceRemoteStore,
        photoStore: any MaintenancePhotoRemoteStore,
        accountDeletionCheck: (@MainActor (String) async throws -> Void)? = nil
    ) -> any VehicleMaintenanceCascadeDeletionPort {
        MaintenanceCascadeDeletionAdapter(
            localRepository: localRepository,
            remoteStore: remoteStore,
            photoStore: photoStore,
            accountDeletionCheck: accountDeletionCheck
        )
    }

    /// 車両削除時に車両別 PID 設定を削除するアダプターを生成します。
    ///
    /// 責務: `AccountVehiclePIDCapabilityErasureRepository` 準拠型を `VehiclePIDCapabilityCascadeDeletionPort` へ橋渡しします。
    /// - Parameter repository: 車両別 PID 設定の消去境界。
    /// - Returns: PID 設定カスケード削除ポート実装。
    static func makePIDCapabilityDeletion(
        repository: any AccountVehiclePIDCapabilityErasureRepository
    ) -> any VehiclePIDCapabilityCascadeDeletionPort {
        VehiclePIDCapabilityCascadeDeletionAdapter(repository: repository)
    }

    /// 車両削除時に車両固有の独自 OBD PID 定義を削除する境界を生成します（`vehicleID == nil` の共通定義は保持）。
    ///
    /// 責務: 製品DB接続から `CustomOBDPIDDefinitionRepository`（DB不在時は利用不能代替）を解決し、車両カスケード削除へ橋渡しします。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - repositoryFactory: DB準備失敗時の診断・代替生成ファクトリ。
    /// - Returns: 独自 OBD PID 定義の削除境界。
    static func makeCustomOBDPIDDeletion(
        database: ApplicationDatabaseConnection,
        repositoryFactory: ProductDatabaseRepositoryFactory = .init()
    ) -> any CustomOBDPIDDefinitionRepository {
        PIDExplorerComposition.makeCustomOBDPIDDefinitionRepository(
            database: database,
            repositoryFactory: repositoryFactory
        )
    }

    /// 車両削除時に車両固有のライブ探索スナップショットを削除する境界を生成します。
    ///
    /// 責務: 製品DB接続から `PIDDiscoverySnapshotRepository`（DB不在時は利用不能代替）を解決し、車両カスケード削除へ橋渡しします。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - repositoryFactory: DB準備失敗時の診断・代替生成ファクトリ。
    /// - Returns: ライブ探索スナップショットの削除境界。
    static func makePIDDiscoverySnapshotDeletion(
        database: ApplicationDatabaseConnection,
        repositoryFactory: ProductDatabaseRepositoryFactory = .init()
    ) -> any PIDDiscoverySnapshotRepository {
        PIDExplorerComposition.makePIDDiscoverySnapshotRepository(
            database: database,
            repositoryFactory: repositoryFactory
        )
    }

    /// アカウント削除・遠隔失効時に CloudKit・GRDB・旧キャッシュの3者を消去するアダプターを生成します。
    ///
    /// 責務: CloudKit 車両カタログ、GRDB `vehicles` テーブル全行、旧 `UserDefaults` キャッシュを統合消去する境界を組み立てます。
    /// - Parameters:
    ///   - localRepository: GRDB 車両保存先。
    ///   - remoteStore: CloudKit 車両カタログ保存先。
    ///   - legacyStore: 旧 `UserDefaults` キャッシュ移行境界。
    /// - Returns: アカウント車両データ消去ポート実装。
    static func makeAccountVehicleDataEraser(
        localRepository: any VehicleRepository,
        remoteStore: any VehicleRemoteStore,
        legacyStore: any LegacyVehicleCatalogMigrationPort
    ) -> any AccountVehicleDataErasurePort {
        AccountVehicleDataEraserAdapter(
            localRepository: localRepository,
            remoteStore: remoteStore,
            legacyStore: legacyStore
        )
    }
}

/// 車両削除時に該当車両の整備記録・整備写真を安全な順序で墓石化・削除します。
@MainActor
private final class MaintenanceCascadeDeletionAdapter: VehicleMaintenanceCascadeDeletionPort {
    /// 楽観ロック競合時の最大再試行回数です。
    private static let maxConflictRetryCount = 3
    /// 端末内の GRDB 整備保存先です。
    private let localRepository: any MaintenanceRecordRepository
    /// 遠隔の整備カタログ保存先です。
    private let remoteStore: any MaintenanceRemoteStore
    /// 遠隔の整備写真保存先です。
    private let photoStore: any MaintenancePhotoRemoteStore
    /// 実行直前にアカウント削除済みの印を確認する処理です。
    private let accountDeletionCheck: (@MainActor (String) async throws -> Void)?

    /// 整備カスケード削除に必要な境界を注入します。
    ///
    /// 責務: 整備カタログ確定後の写真物理削除を強制するための依存境界を固定します。
    init(
        localRepository: any MaintenanceRecordRepository,
        remoteStore: any MaintenanceRemoteStore,
        photoStore: any MaintenancePhotoRemoteStore,
        accountDeletionCheck: (@MainActor (String) async throws -> Void)?
    ) {
        self.localRepository = localRepository
        self.remoteStore = remoteStore
        self.photoStore = photoStore
        self.accountDeletionCheck = accountDeletionCheck
    }

    /// 指定車両の整備記録を墓石化し、遠隔カタログ確定後に孤立写真を削除し、最後にローカルへ反映します。
    ///
    /// 責務: ローカル 0 件時でもリモート上の未削除整備記録を取り残さず、競合時は再取得して最大 3 回まで再試行します。
    func deleteMaintenanceRecords(
        forVehicleID vehicleID: VehicleID,
        accountIdentifier: String,
        deletedAt: Date
    ) async throws {
        for attempt in 0..<Self.maxConflictRetryCount {
            try Task.checkCancellation()
            do {
                try await deleteOnce(forVehicleID: vehicleID, accountIdentifier: accountIdentifier, deletedAt: deletedAt)
                return
            } catch MaintenanceRemoteStoreError.conflict where attempt + 1 < Self.maxConflictRetryCount {
                continue
            }
        }
        throw MaintenanceRemoteStoreError.conflict
    }

    /// 1回分の整備記録墓石化・遠隔カタログ保存・不要写真削除・ローカル反映を実行します。
    ///
    /// 責務: 遠隔カタログの楽観ロック保存成功後にのみ写真物理削除とローカル反映を実行します。
    private func deleteOnce(
        forVehicleID vehicleID: VehicleID,
        accountIdentifier: String,
        deletedAt: Date
    ) async throws {
        try await accountDeletionCheck?(accountIdentifier)
        let remoteSnapshot = try await remoteStore.fetchCatalog(for: accountIdentifier)
        let local = try await localRepository.records(for: accountIdentifier)
        let merged = SynchronizeMaintenanceRecordsUseCase.merge(local: local, remote: remoteSnapshot.records)
        let hasActiveInMerged = merged.contains { $0.vehicleID == vehicleID && $0.deletedAt == nil }
        let hasActiveInLocal = local.contains { $0.vehicleID == vehicleID && $0.deletedAt == nil }
        guard hasActiveInMerged || hasActiveInLocal else { return }

        let localWithPhotos = Self.applyVehicleTombstones(
            to: merged,
            vehicleID: vehicleID,
            deletedAt: deletedAt,
            availableImages: Self.collectImages(local: local, remote: remoteSnapshot.records)
        )
        let catalogRecords = Self.strippingImages(localWithPhotos)
        let livePhotoIDs = Set(localWithPhotos.filter { $0.deletedAt == nil }.flatMap(\.photos).map(\.id))
        let obsoletePhotoIDs = Set((local + remoteSnapshot.records).flatMap(\.photos).map(\.id))
            .subtracting(livePhotoIDs)

        try await remoteStore.saveCatalog(
            catalogRecords,
            expectedChangeTag: remoteSnapshot.changeTag,
            for: accountIdentifier
        )
        if !obsoletePhotoIDs.isEmpty {
            try await photoStore.deletePhotos(obsoletePhotoIDs, for: accountIdentifier)
        }
        try await localRepository.replaceAll(localWithPhotos, for: accountIdentifier)
    }

    /// 指定車両の整備記録へ墓石を適用し、他車両の写真バイナリを復元します。
    ///
    /// 責務: 削除対象車両の記録のみ写真を空にし、他車両の有効記録に存在する写真データを維持します。
    private static func applyVehicleTombstones(
        to records: [MaintenanceRecord],
        vehicleID: VehicleID,
        deletedAt: Date,
        availableImages: [UUID: Data]
    ) -> [MaintenanceRecord] {
        records.map { record in
            var copy = record
            if copy.vehicleID == vehicleID, copy.deletedAt == nil {
                copy.deletedAt = deletedAt
                copy.updatedAt = max(copy.updatedAt, deletedAt)
                copy.photos = []
                return copy
            }
            if copy.deletedAt != nil {
                copy.photos = []
                return copy
            }
            copy.photos = copy.photos.map { photo in
                guard !photo.hasImageData, let data = availableImages[photo.id] else { return photo }
                return MaintenancePhoto(id: photo.id, data: data, caption: photo.caption, capturedAt: photo.capturedAt)
            }
            return copy
        }
    }

    /// ローカルとリモートにある写真バイナリを写真 ID ごとに収集します。
    ///
    /// 責務: 他車両の整備記録写真データをローカル保存用へ引き継ぐための辞書を作ります。
    private static func collectImages(local: [MaintenanceRecord], remote: [MaintenanceRecord]) -> [UUID: Data] {
        var result: [UUID: Data] = [:]
        for photo in (remote + local).flatMap(\.photos) where photo.hasImageData {
            result[photo.id] = photo.data
        }
        return result
    }

    /// 遠隔カタログ保存用に全写真のバイナリを空にします。
    ///
    /// 責務: カタログ JSON へ画像データ本体が含まれないようにします。
    private static func strippingImages(_ records: [MaintenanceRecord]) -> [MaintenanceRecord] {
        records.map { record in
            var copy = record
            copy.photos = record.photos.map {
                MaintenancePhoto(id: $0.id, data: Data(), caption: $0.caption, capturedAt: $0.capturedAt)
            }
            return copy
        }
    }
}

/// 車両削除時に車両別 PID 設定を消去するアダプターです。
private struct VehiclePIDCapabilityCascadeDeletionAdapter: VehiclePIDCapabilityCascadeDeletionPort {
    /// 車両別 PID 設定の消去境界です。
    private let repository: any AccountVehiclePIDCapabilityErasureRepository

    /// 消去境界を注入して生成します。
    ///
    /// 責務: PID 設定削除先を固定します。
    init(repository: any AccountVehiclePIDCapabilityErasureRepository) {
        self.repository = repository
    }

    /// 指定車両の PID 対応情報・収集選択を削除します。
    ///
    /// 責務: 単一車両 ID を配列境界へ渡して削除を実行します。
    func deleteCapabilities(for vehicleID: VehicleID) throws {
        try repository.deleteCapabilities(for: [vehicleID])
    }
}

/// CloudKit 車両カタログ・GRDB `vehicles` 全行・旧 `UserDefaults` キャッシュを統合消去します。
@MainActor
private final class AccountVehicleDataEraserAdapter: AccountVehicleDataErasurePort {
    /// GRDB 車両保存先です。
    private let localRepository: any VehicleRepository
    /// CloudKit 車両カタログ保存先です。
    private let remoteStore: any VehicleRemoteStore
    /// 旧 `UserDefaults` キャッシュ移行境界です。
    private let legacyStore: any LegacyVehicleCatalogMigrationPort

    /// 3者の消去対象境界を注入して生成します。
    ///
    /// 責務: アカウント削除・遠隔失効で参照する車両データ保存先すべてを固定します。
    init(
        localRepository: any VehicleRepository,
        remoteStore: any VehicleRemoteStore,
        legacyStore: any LegacyVehicleCatalogMigrationPort
    ) {
        self.localRepository = localRepository
        self.remoteStore = remoteStore
        self.legacyStore = legacyStore
    }

    /// CloudKit 上の車両カタログを削除します。
    ///
    /// 責務: 指定アカウントの CloudKit 車両データを削除済み状態にします。
    func deleteAllVehicleData(for accountIdentifier: String) async throws {
        try await remoteStore.deleteAllVehicleData(for: accountIdentifier)
    }

    /// GRDB（墓石含む）と旧キャッシュから対象アカウントの全車両 ID を重複なく収集します。
    ///
    /// 責務: 車両別 PID 設定削除用に、DB 利用不能時は失敗を送出しつつ全車両 ID を収集します。
    func localVehicleIDs(for accountIdentifier: String) async throws -> [VehicleID] {
        let grdbIDs = try await localRepository.allVehiclesIncludingDeleted(for: accountIdentifier).map(\.id)
        let legacyIDs = legacyStore.legacyVehicles(for: accountIdentifier).map(\.id)
        var seen = Set<VehicleID>()
        return (grdbIDs + legacyIDs).filter { seen.insert($0).inserted }
    }

    /// GRDB の全車両行（墓石含む）と旧キャッシュを削除します。
    ///
    /// 責務: 遠隔失効・アカウント削除時に DB 利用不能なら失敗を送出し、成功時はローカル車両データを完全消去します。
    func removeLocalVehicleCache(for accountIdentifier: String) async throws {
        try await localRepository.deleteAllVehicles(for: accountIdentifier)
        legacyStore.clearLegacyCache(for: accountIdentifier)
    }
}
