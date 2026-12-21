import ZD8Domain
/// 常駐リンクが接続・探索・接続試行中として扱っているBluetoothアダプター候補を探索結果へ統合するための境界です。
@MainActor
protocol ResidentAdapterDiscoveryStatePort {
    /// 常駐リンクが現在扱っている接続中Bluetoothアダプター候補を返します。
    ///
    /// 責務: スキャンに現れない常駐リンク側の接続中アダプターを、既定設定と照合可能な候補として返します。
    /// - Returns: 常駐リンクが接続・探索・接続試行中のBluetoothアダプター。該当がなければ `nil`。
    func connectedBluetoothAdapter() -> DiscoveredAdapter?
}
