import Foundation
import ZD8Domain

/// 既存の `VehicleRepository` を包み、旧 `UserDefaults` 車両キャッシュをオフライン・非空 DB でも決定論的に移行します。
@MainActor
final class LegacyMigratingVehicleRepository: VehicleRepository {
    /// 移行先のローカル車両保存先（GRDB または利用不能代替）です。
    private let base: any VehicleRepository
    /// 旧 `UserDefaults` キャッシュの読取・削除境界です。
    private let legacyMigration: any LegacyVehicleCatalogMigrationPort
    /// 同一アカウントの並行移行を直列化するための進行中タスクです。
    private var inFlightMigrations: [String: Task<Void, Error>] = [:]

    /// 移行先保存先と旧キャッシュ移行境界を注入して生成します。
    ///
    /// 責務: ローカル正本へのアクセス前に未移行キャッシュを安全に取り込むラッパーを構成します。
    /// - Parameters:
    ///   - base: 移行先の `VehicleRepository`。
    ///   - legacyMigration: 旧キャッシュ読取・削除境界。
    init(
        base: any VehicleRepository,
        legacyMigration: any LegacyVehicleCatalogMigrationPort
    ) {
        self.base = base
        self.legacyMigration = legacyMigration
    }

    /// 旧キャッシュが残存していれば GRDB へ非破壊マージして移行し、有効車両一覧を返します。
    ///
    /// 責務: オフライン初回起動や BG 起動時の読込でも旧キャッシュを取りこぼさず GRDB へ移行してから返却します。
    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        try await migrateIfNeeded(for: accountIdentifier)
        return try await base.loadVehicles(for: accountIdentifier)
    }

    /// 旧キャッシュが残存していれば GRDB へ移行した上で、墓石を含む全車両を返します。
    ///
    /// 責務: 同期やアカウント削除前に旧キャッシュの内容も漏れなくローカル正本へ統合します。
    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        try await migrateIfNeeded(for: accountIdentifier)
        return try await base.allVehiclesIncludingDeleted(for: accountIdentifier)
    }

    /// 未移行キャッシュがあれば先に取り込んでから車両1件を保存します。
    ///
    /// 責務: 新規追加後に旧キャッシュが上書き・取り残される競合を防ぎます。
    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {
        try await migrateIfNeeded(for: accountIdentifier)
        try await base.saveVehicle(vehicle, for: accountIdentifier)
    }

    /// 未移行キャッシュの移行完了を待ってからアカウント内一覧を置き換えます。
    ///
    /// 責務: 進行中移行との競合を直列化して同期結果を保存します。
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {
        try await migrateIfNeeded(for: accountIdentifier)
        try await base.replaceAll(vehicles, for: accountIdentifier)
    }

    /// 未移行キャッシュがあれば先に取り込んでから対象車両へ削除墓石を設定します。
    ///
    /// 責務: 旧キャッシュのみに残っていた車両の削除も確実に墓石へ移行します。
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {
        try await migrateIfNeeded(for: accountIdentifier)
        try await base.deleteVehicle(id: id, for: accountIdentifier)
    }

    /// 進行中の移行完了を待ち、GRDB 全行および旧キャッシュをすべて削除します。
    ///
    /// 責務: アカウント削除・遠隔失効時に DB 保存先と旧キャッシュ双方を確実に消去します。
    func deleteAllVehicles(for accountIdentifier: String) async throws {
        if let existing = inFlightMigrations[accountIdentifier] {
            _ = try? await existing.value
        }
        try await base.deleteAllVehicles(for: accountIdentifier)
        legacyMigration.clearLegacyCache(for: accountIdentifier)
    }

    /// 指定アカウントに旧キャッシュが残っていれば GRDB へ決定論的マージを行い、保存確定後に旧キーを削除します。
    ///
    /// 責務: 元の `updatedAt` を保持したまま現在 GRDB 状態とマージし、GRDB 書込失敗時は旧キャッシュを消去しません。
    private func migrateIfNeeded(for accountIdentifier: String) async throws {
        if let existing = inFlightMigrations[accountIdentifier] {
            try await existing.value
            return
        }
        let task = Task<Void, Error> { @MainActor [base, legacyMigration] in
            let legacy = legacyMigration.legacyVehicles(for: accountIdentifier)
            guard !legacy.isEmpty else { return }
            let currentLocal = try await base.allVehiclesIncludingDeleted(for: accountIdentifier)
            let merged = VehicleCatalogReconciliation.merge(local: currentLocal, remote: legacy)
            try await base.replaceAll(merged, for: accountIdentifier)
            legacyMigration.clearLegacyCache(for: accountIdentifier)
        }
        inFlightMigrations[accountIdentifier] = task
        defer { inFlightMigrations[accountIdentifier] = nil }
        try await task.value
    }
}
