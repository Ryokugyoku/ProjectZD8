import Foundation
@testable import ProjectZD8

/// `DrivingEnvironmentSettingsPort` のテストダブルです。
nonisolated final class DrivingEnvironmentSettingsFake: DrivingEnvironmentSettingsPort, @unchecked Sendable {
    private let lock = NSLock()
    private var defaultEnabled: Bool
    private var overridesByAccount: [String: Bool] = [:]

    /// 初期化します。
    ///
    /// 責務: 既定の自動気象取得フラグを指定して初期化します。
    init(defaultEnabled: Bool = true) {
        self.defaultEnabled = defaultEnabled
    }

    /// 既定の設定値を更新します。
    ///
    /// 責務: 個別上書きがないアカウントへ返す既定値を変更します。
    func setDefaultEnabled(_ enabled: Bool) {
        lock.withLock { defaultEnabled = enabled }
    }

    /// 特定アカウントの設定値を上書きします。
    ///
    /// 責務: アカウントごとの自動取得 ON/OFF 条件を差し替えます。
    func setEnabled(_ enabled: Bool, for accountIdentifier: String) {
        lock.withLock { overridesByAccount[accountIdentifier] = enabled }
    }

    /// 指定アカウントの自動気象取得設定を返します。
    ///
    /// 責務: 個別設定または既定設定を返します。
    func isAutomaticWeatherFetchEnabled(for accountIdentifier: String) async -> Bool {
        lock.withLock { overridesByAccount[accountIdentifier] ?? defaultEnabled }
    }
}
