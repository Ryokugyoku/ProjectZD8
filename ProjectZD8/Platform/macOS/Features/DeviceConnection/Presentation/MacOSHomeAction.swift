import ZD8Domain
#if os(macOS)
/// macOS HOMEのアダプター導線から通知する表示操作です。
enum MacOSHomeAction: Equatable {
    /// デフォルトアダプターの設定開始を通知します。
    case adapterSetupRequested
    /// OBD識別を含む車両接続フローの開始を通知します。
    case vehicleConnectionRequested(OBDConnectionEndpoint)
    /// PID取得と通信セッションの安全な終了を通知します。
    case vehicleDisconnectionRequested
}
#endif
