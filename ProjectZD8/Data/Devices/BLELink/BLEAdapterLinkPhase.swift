#if os(iOS) || os(macOS)
/// 常駐BLEリンクの状態として公開しない内部の進行段階です。
enum BLEAdapterLinkPhase: Equatable {
    /// `start` されていません。
    case inactive
    /// Bluetoothが `poweredOn` になるのを待っています。
    case waitingForPower
    /// 登録済みアダプターの広告をスキャンしています。
    case scanning
    /// 接続要求の結果を待っています。
    case connecting
    /// Service探索の結果を待っています。
    case discoveringServices
    /// Service別Characteristic探索の結果を待っています。
    case discoveringCharacteristics
    /// Notify有効化の結果を待っています。
    case enablingNotify
    /// 再試行のために出した接続キャンセルの完了(切断通知)を待っています。
    case cancellingForRetry
    /// 送受信できます。
    case ready
    /// 終端の失敗で止まっています。`stop()`→`start(preference:)` でやり直します。
    case terminal
}
#endif
