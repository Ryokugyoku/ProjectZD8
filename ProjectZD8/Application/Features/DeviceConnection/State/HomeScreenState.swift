import ZD8Domain
/// ホーム画面の配置・統一接続ステータス・アダプターカード・セッション見出しの表示内容です。
///
/// iOSとmacOSで共通の判定です。OSごとの接続先の規則は呼び出し側が `connectionEndpoint` に反映します。
struct HomeScreenState: Equatable {
    /// 画面の配置です。
    let layout: HomeScreenLayout
    /// state 裏付けと常駐リンク監視を統合した接続ステータスです。
    let connectionStatus: HomeConnectionStatus
    /// アダプターカードの内容です。配置にかかわらず常に計算します。
    let adapterCard: HomeAdapterCardContent
    /// セッション見出しの内容です。接続中の配置の時だけ値を持ちます。
    let sessionHeader: HomeSessionHeaderContent?

    /// アダプターの接続可否・リアルタイム表示の状態・記録中のセッション・登録車両・常駐監視状態からホームの内容を生成します。
    ///
    /// 責務: 接続中かどうかで配置を選び、統一接続ステータス・アダプターカード・セッション見出しを組み立てます。
    /// - Parameters:
    ///   - defaultAdapterAvailability: 保存済みアダプターの現在の接続可否。
    ///   - connectionEndpoint: OSごとの規則で選んだ接続先。接続できなければ `nil`。
    ///   - telemetry: 現在のリアルタイム表示状態。
    ///   - activeSession: 記録中の接続セッション。なければ `nil`。
    ///   - vehicles: 登録済み車両の一覧。
    ///   - supervisionState: iOS 常駐リンク監視の状態。macOS や未連携時は `nil`。
    ///   - defaultAdapterTransport: 既定アダプターの物理接続方式。未指定時は `nil`。
    ///   - linkState: iOS 常駐リンクの現在状態。未指定または macOS では `nil`。
    init(
        defaultAdapterAvailability: DefaultAdapterAvailability,
        connectionEndpoint: OBDConnectionEndpoint?,
        telemetry: LiveTelemetryState,
        activeSession: ConnectionSession?,
        vehicles: [VehicleProfile],
        supervisionState: AdapterLinkSupervisionState? = nil,
        defaultAdapterTransport: OBDConnectionEndpoint.Transport? = nil,
        linkState: AdapterLinkState? = nil
    ) {
        layout = telemetry.isConnectionActive ? .connectedSession : .adapterSetup
        let status = HomeConnectionStatus(
            telemetry: telemetry,
            defaultAdapterAvailability: defaultAdapterAvailability,
            connectionEndpoint: connectionEndpoint,
            supervisionState: supervisionState,
            defaultAdapterTransport: defaultAdapterTransport,
            linkState: linkState
        )
        connectionStatus = status
        adapterCard = HomeAdapterCardContent(
            availability: defaultAdapterAvailability,
            connectionEndpoint: connectionEndpoint,
            supervisionState: supervisionState,
            connectionTransport: defaultAdapterTransport,
            linkState: linkState
        )
        sessionHeader = layout == .connectedSession
            ? HomeSessionHeaderContent(
                telemetry: telemetry,
                activeSession: activeSession,
                vehicles: vehicles,
                adapterName: defaultAdapterAvailability.displayName,
                connectionStatus: status
            )
            : nil
    }
}
