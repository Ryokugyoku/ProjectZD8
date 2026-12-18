import Foundation

/// 走行後の自動気象データ取得設定を読み取るポートです。
nonisolated protocol DrivingEnvironmentSettingsPort: Sendable {
    /// 指定アカウントで気象データの自動取得が有効かどうかを返します。
    ///
    /// 責務: バックグラウンド後処理および手動取得時の設定可否判定に必要な値を解決します。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: 自動気象取得が有効な場合は `true`。
    func isAutomaticWeatherFetchEnabled(for accountIdentifier: String) async -> Bool
}
