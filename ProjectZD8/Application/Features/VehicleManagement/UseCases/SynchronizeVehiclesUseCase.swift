import Foundation
import ZD8Domain

/// ローカル（GRDB）と遠隔（CloudKit）の車両カタログを墓石・更新日時基準で双方向統合します。
@MainActor
struct SynchronizeVehiclesUseCase {
    /// 楽観ロック競合時の最大再試行回数です。
    private static let maxConflictRetryCount = 3

    /// 端末内の GRDB 車両保存先です。
    private let localRepository: any VehicleRepository
    /// 端末間で共有する遠隔車両カタログストアです。
    private let remoteStore: any VehicleRemoteStore
    /// 旧 `UserDefaults` 車両キャッシュの移行ポートです。
    private let legacyMigration: (any LegacyVehicleCatalogMigrationPort)?
    /// 同期の直前にアカウントの削除済みの印を確認する処理です。
    private let accountDeletionCheck: (@MainActor (String) async throws -> Void)?

    /// ローカル保存先・遠隔ストア・旧キャッシュ移行境界を注入して生成します。
    ///
    /// 責務: 車両カタログ双方向同期に必要な保存先と削除確認境界を固定します。
    /// - Parameters:
    ///   - localRepository: GRDB などの端末内保存先。
    ///   - remoteStore: CloudKit などの端末間共有先。
    ///   - legacyMigration: 旧 `UserDefaults` キャッシュの移行境界。省略時は移行を行いません。
    ///   - accountDeletionCheck: 同期直前に削除済みの印を確認する処理。省略時は確認しません。
    init(
        localRepository: any VehicleRepository,
        remoteStore: any VehicleRemoteStore,
        legacyMigration: (any LegacyVehicleCatalogMigrationPort)? = nil,
        accountDeletionCheck: (@MainActor (String) async throws -> Void)? = nil
    ) {
        self.localRepository = localRepository
        self.remoteStore = remoteStore
        self.legacyMigration = legacyMigration
        self.accountDeletionCheck = accountDeletionCheck
    }

    /// ローカル・旧キャッシュ・遠隔カタログを統合し、双方へ同一集合を反映します。
    ///
    /// 責務: 遠隔取得後に最新ローカルを再読込してマージし、楽観ロック競合時は最新状態で再試行した上で
    /// 削除墓石を除く有効車両を更新日時の新しい順で返します。
    /// - Parameter accountIdentifier: 同期対象の Apple アカウント識別子。
    /// - Returns: 削除墓石を除き更新日時の新しい順に並ぶ有効車両一覧。
    /// - Throws: ローカル読書き・遠隔同期・アカウント削除確認に失敗した場合のエラー。
    func execute(accountIdentifier: String) async throws -> [VehicleProfile] {
        for attempt in 0..<Self.maxConflictRetryCount {
            try Task.checkCancellation()
            do {
                return try await synchronizeOnce(for: accountIdentifier)
            } catch VehicleRemoteStoreError.conflict where attempt + 1 < Self.maxConflictRetryCount {
                continue
            }
        }
        throw VehicleRemoteStoreError.conflict
    }

    /// 1回分の双方向マージ・ローカル保存・遠隔楽観ロック保存を実行します。
    ///
    /// 責務: 遠隔フェッチ完了後に最新ローカルと旧キャッシュを再読込してマージし、ローカル確定後に遠隔へ保存します。
    /// - Parameter accountIdentifier: 同期対象の Apple アカウント識別子。
    /// - Returns: 削除墓石を除く有効車両一覧。
    private func synchronizeOnce(for accountIdentifier: String) async throws -> [VehicleProfile] {
        try Task.checkCancellation()
        try await accountDeletionCheck?(accountIdentifier)
        try Task.checkCancellation()
        let remoteSnapshot = try await remoteStore.fetchCatalog(for: accountIdentifier)
        try Task.checkCancellation()
        let local = try await localRepository.allVehiclesIncludingDeleted(for: accountIdentifier)
        try Task.checkCancellation()
        let legacy = legacyMigration?.legacyVehicles(for: accountIdentifier) ?? []
        let localWithLegacy = legacy.isEmpty
            ? local
            : VehicleCatalogReconciliation.merge(local: local, remote: legacy)
        let merged = VehicleCatalogReconciliation.merge(local: localWithLegacy, remote: remoteSnapshot.vehicles)
        try Task.checkCancellation()
        try await localRepository.replaceAll(merged, for: accountIdentifier)
        if Self.shouldSaveRemote(merged: merged, remoteSnapshot: remoteSnapshot) {
            try Task.checkCancellation()
            try await remoteStore.saveCatalog(
                merged,
                expectedChangeTag: remoteSnapshot.changeTag,
                for: accountIdentifier
            )
            try Task.checkCancellation()
        }
        if !legacy.isEmpty {
            try Task.checkCancellation()
            legacyMigration?.clearLegacyCache(for: accountIdentifier)
        }
        return merged
            .filter { $0.deletedAt == nil }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// 統合結果を遠隔へ保存すべきかどうかを判定します。
    ///
    /// 責務: 新規作成が空で終わる場合や、すでに遠隔と完全一致する場合の無駄な CloudKit 更新を防ぎます。
    private static func shouldSaveRemote(
        merged: [VehicleProfile],
        remoteSnapshot: VehicleRemoteCatalogSnapshot
    ) -> Bool {
        if remoteSnapshot.changeTag == nil {
            return !merged.isEmpty
        }
        return merged != remoteSnapshot.vehicles
    }
}
