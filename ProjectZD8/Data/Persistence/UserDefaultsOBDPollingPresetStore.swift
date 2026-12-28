import Foundation
import ZD8Domain

/// `UserDefaults` を使って OBD ポーリングプリセットを端末ローカルに保持します(iCloudへは同期しません)。
nonisolated final class UserDefaultsOBDPollingPresetStore: OBDPollingPresetPreferencePort {
    /// 設定を保存する `UserDefaults` です。
    private let defaults: UserDefaults
    /// 設定を識別するキーです。
    private let key: String

    /// 保存先とキーを注入してストアを生成します。
    ///
    /// 責務: 設定の保存先を1件の `UserDefaults` キーへ固定します。
    /// - Parameters:
    ///   - defaults: 設定を保存する `UserDefaults`。
    ///   - key: 設定を識別するキー。
    init(
        defaults: UserDefaults = .standard,
        key: String = "deviceConnection.obdPollingPreset"
    ) {
        self.defaults = defaults
        self.key = key
    }

    /// 保存済みのプリセットを読み込みます。
    ///
    /// 責務: 保存済みのプリセットを返し、未保存・文字列でない値・未知の識別子は既定の `.standard` として扱います。
    /// - Returns: 保存済みのプリセット。
    func load() -> OBDPollingPreset {
        guard let rawValue = defaults.object(forKey: key) as? String else { return .standard }
        return OBDPollingPreset(rawValue: rawValue) ?? .standard
    }

    /// プリセットを保存します。
    ///
    /// 責務: 1件のプリセットを置き換えて保存します。
    /// - Parameter preset: 保存するプリセット。
    func save(_ preset: OBDPollingPreset) {
        defaults.set(preset.rawValue, forKey: key)
    }

    /// 保存済みのプリセットを削除します。
    ///
    /// 責務: 端末ローカルの設定キーを存在しない状態へします。
    func remove() {
        defaults.removeObject(forKey: key)
    }
}
