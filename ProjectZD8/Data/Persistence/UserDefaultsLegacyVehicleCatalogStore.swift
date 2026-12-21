import Foundation
import ZD8Domain

/// 旧バージョンの `UserDefaults` 車両カタログキャッシュを読み出し、移行後に削除します。
@MainActor
final class UserDefaultsLegacyVehicleCatalogStore: LegacyVehicleCatalogMigrationPort {
    /// 旧車両カタログを保持する `UserDefaults` です。
    private let defaults: UserDefaults

    /// 保存先 `UserDefaults` を注入して生成します。
    ///
    /// 責務: 旧 `vehicle.catalog.v1.<sha256>` キーのアクセス先を固定します。
    /// - Parameter defaults: 参照・削除対象の `UserDefaults`。既定は `.standard`。
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 指定アカウントの旧キャッシュに残存する車両一覧を読み出します。
    ///
    /// 責務: 旧 `UserDefaults` キャッシュキーから復元可能な車両プロフィールを返します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Returns: 復号できた車両一覧。未保存または破損時は空配列。
    func legacyVehicles(for accountIdentifier: String) -> [VehicleProfile] {
        guard let data = defaults.data(forKey: Self.cacheKey(for: accountIdentifier)) else { return [] }
        return (try? JSONDecoder().decode([VehicleProfile].self, from: data)) ?? []
    }

    /// 指定アカウントの旧キャッシュキーを削除します。
    ///
    /// 責務: GRDB 移行確定後に旧キャッシュキーを `UserDefaults` から除去します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    func clearLegacyCache(for accountIdentifier: String) {
        defaults.removeObject(forKey: Self.cacheKey(for: accountIdentifier))
    }

    /// 指定アカウントの旧車両カタログキャッシュキーを返します。
    ///
    /// 責務: `CloudKitVehicleRepository` と同一の SHA-256 フィンガープリント付きキー形式を生成します。
    /// - Parameter accountIdentifier: Apple アカウントのアプリ固有識別子。
    /// - Returns: `vehicle.catalog.v1.<sha256>` 形式のキー。
    static func cacheKey(for accountIdentifier: String) -> String {
        "vehicle.catalog.v1.\(CloudKitAccountFingerprint.value(for: accountIdentifier))"
    }
}
