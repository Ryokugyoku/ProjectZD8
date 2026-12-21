import ZD8Domain
/// 旧バージョンの `UserDefaults` 車両カタログキャッシュを読み取り、移行後に削除する能力です。
@MainActor
protocol LegacyVehicleCatalogMigrationPort {
    /// 指定アカウントの旧キャッシュに残存する車両一覧を読み出します。
    ///
    /// 責務: GRDB移行前の旧キャッシュから復元可能な車両プロフィールを返します。
    /// - Parameter accountIdentifier: Appleアカウントのアプリ固有識別子。
    /// - Returns: 復元できた車両一覧。未保存または破損時は空配列。
    func legacyVehicles(for accountIdentifier: String) -> [VehicleProfile]

    /// 指定アカウントの旧キャッシュキーを削除します。
    ///
    /// 責務: GRDBへ決定論的移行が完了した旧キャッシュキーを端末から除去します。
    /// - Parameter accountIdentifier: Appleアカウントのアプリ固有識別子。
    func clearLegacyCache(for accountIdentifier: String)
}
