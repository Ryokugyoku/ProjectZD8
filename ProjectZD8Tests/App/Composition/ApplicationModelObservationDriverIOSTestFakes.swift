#if os(iOS)
import Foundation
@testable import ProjectZD8
import ZD8Domain

/// iOS `ApplicationModelObservationDriver` テスト用の空探索ポートです。
@MainActor
final class EmptyIOSDriverDiscoveryPort: AdapterDiscoveryPort {
    /// 空のアダプター一覧を返します。
    ///
    /// 責務: テスト中にフル探索が発生しても実デバイス探索を行わないことを保証します。
    func discoverAdapters(for _: AdapterTransportMode) async throws -> [DiscoveredAdapter] { [] }
}

/// iOS `ApplicationModelObservationDriver` テスト用の固定既定アダプター設定ポートです。
final class FixedIOSDriverPreferencePort: DefaultAdapterPreferencePort {
    private let preference: DefaultAdapterPreference?

    /// 読込時に返す既定設定を注入して生成します。
    ///
    /// 責務: テスト対象の既定アダプター設定を固定します。
    init(preference: DefaultAdapterPreference?) {
        self.preference = preference
    }

    /// 注入済みの既定アダプター設定を返します。
    ///
    /// 責務: `load()` 要求へ固定値で応答します。
    func load() -> DefaultAdapterPreference? {
        preference
    }

    /// 保存要求を無視します。
    ///
    /// 責務: 観測テストでは保存副作用を必要としないため何もしません。
    func save(_: DefaultAdapterPreference) {}
}

/// iOS `ApplicationModelObservationDriver` テスト用の空アカウント設定ストアです。
@MainActor
final class EmptyIOSDriverSettingsStore: AccountSettingsStorePort {
    /// 常に `nil` を返します。
    ///
    /// 責務: 既存設定がない初期状態を返します。
    func load(for _: String) -> AccountSettings? { nil }

    /// 保存要求を無視します。
    ///
    /// 責務: テスト中の設定保存副作用を抑止します。
    func save(_: AccountSettings, for _: String) {}

    /// 観測開始要求を無視します。
    ///
    /// 責務: 外部変更通知を発生させません。
    func startObserving(for _: String, receive _: @escaping (AccountSettings) -> Void) {}

    /// 観測停止要求を無視します。
    ///
    /// 責務: 停止副作用なしを保証します。
    func stopObserving() {}
}

/// iOS `ApplicationModelObservationDriver` テスト用の空メンテナンスリモートストアです。
@MainActor
final class EmptyIOSDriverMaintenanceRemote: MaintenanceRemoteStore {
    /// 空のリモートカタログを返します。
    ///
    /// 責務: 同期処理が空応答で完了することを保証します。
    func fetchCatalog(for _: String) async throws -> MaintenanceRemoteCatalogSnapshot {
        MaintenanceRemoteCatalogSnapshot(records: [], changeTag: nil)
    }

    /// 保存要求を無視します。
    ///
    /// 責務: リモート書き込みを行いません。
    func saveCatalog(_: [MaintenanceRecord], expectedChangeTag _: String?, for _: String) async throws {}
}
#endif
