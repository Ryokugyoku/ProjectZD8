#if os(iOS)
import ZD8Domain

/// iOS設定画面の操作に伴う状態遷移後に実行する副作用を表します。
enum IOSSettingsActionEffect: Equatable {
    /// Bluetooth候補の最新探索を開始します。
    case startBluetoothDiscovery

    /// 進行中のBluetooth候補探索を中止します。
    case cancelDiscovery

    /// 現在の既定アダプター設定に応じた軽量再照合を実行します。
    case refreshPreference

    /// 指定した候補をプライマリー既定アダプター設定として保存します。
    case savePrimaryPreference(DiscoveredAdapter)
}
#endif
