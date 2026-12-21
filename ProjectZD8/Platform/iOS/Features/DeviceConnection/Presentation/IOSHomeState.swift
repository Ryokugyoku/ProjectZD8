import ZD8Domain
#if os(iOS)
/// iOSホームの表示状態です。iOSの接続先の規則だけを持ち、配置と内容は共通の `HomeScreenState` に任せます。
struct IOSHomeState: Equatable {
    /// ナビゲーションバー右端に配置する主要アクションの表示内容です。
    struct ToolbarItemContent: Equatable {
        /// ボタンタイトルのローカライズキーです。
        let titleKey: String
        /// ボタンの SF Symbol 名です。
        let symbolName: String
        /// 破壊的操作（切断・記録停止）として表示するかどうかです。
        let isDestructive: Bool
        /// ボタンを有効にするかどうかです。
        let isEnabled: Bool
        /// アクセシビリティ識別子です。
        let accessibilityIdentifier: String
        /// 押下時に通知する操作です。無効な状態では `nil` の場合があります。
        let action: IOSHomeAction?
    }

    /// デフォルトアダプターの設定、未検出、接続可能を区別する共通状態です。
    let defaultAdapterAvailability: DefaultAdapterAvailability
    /// 常駐リンク監視の現在状態です。
    let supervisionState: AdapterLinkSupervisionState
    /// 常駐BLEリンク自体の現在状態です。
    let linkState: AdapterLinkState?
    /// ホームの配置、統一接続ステータス、アダプターカード、セッション見出しの内容です。
    let screen: HomeScreenState

    /// state 裏付けと常駐リンク監視を統合した統一接続ステータスです。
    var connectionStatus: HomeConnectionStatus {
        screen.connectionStatus
    }

    /// ナビゲーションバー右端に配置する主要アクションの表示内容です。
    ///
    /// 責務: 統一接続ステータスのツールバー操作種別を iOS ツールバーボタンの表示仕様と操作へ変換します。
    var toolbarItem: ToolbarItemContent {
        switch screen.connectionStatus.toolbarAction {
        case let .disconnect(isEnabled):
            return ToolbarItemContent(
                titleKey: "home.toolbar.disconnect",
                symbolName: "stop.circle.fill",
                isDestructive: true,
                isEnabled: isEnabled,
                accessibilityIdentifier: "ios-home-disconnect",
                action: isEnabled ? .vehicleDisconnectionRequested : nil
            )
        case let .connect(endpoint):
            return ToolbarItemContent(
                titleKey: "home.toolbar.connect",
                symbolName: "antenna.radiowaves.left.and.right",
                isDestructive: false,
                isEnabled: endpoint != nil,
                accessibilityIdentifier: "ios-home-toolbar-action",
                action: endpoint.map { .vehicleConnectionRequested($0) }
            )
        case .setupAdapter:
            return ToolbarItemContent(
                titleKey: "home.toolbar.setup_adapter",
                symbolName: "slider.horizontal.3",
                isDestructive: false,
                isEnabled: true,
                accessibilityIdentifier: "ios-home-toolbar-action",
                action: .adapterSetupRequested
            )
        }
    }

    /// iOSの設定状態、PID取得状態、記録中のセッション、登録車両、常駐監視状態からホームの表示状態を作ります。
    ///
    /// 責務: iOSの設定状態をデフォルトアダプターの状態へ縮約し、iOSの接続先の規則で共通のホーム表示状態を作ります。
    /// - Parameters:
    ///   - settingsState: 現在のiOS設定表示状態。
    ///   - liveTelemetryState: 接続中かどうかと車両の判定に使うPID取得状態。
    ///   - activeSession: 記録中の接続セッション。記録していなければ `nil`。
    ///   - vehicles: 車両名の解決に使う登録車両。
    ///   - supervisionState: iOS 常駐リンク監視の現在状態。既定値は `.standby`。
    ///   - linkState: iOS 常駐BLEリンクの現在状態。既定値は `nil`。
    init(
        settingsState: IOSSettingsState,
        liveTelemetryState: LiveTelemetryState = .init(),
        activeSession: ConnectionSession? = nil,
        vehicles: [VehicleProfile] = [],
        supervisionState: AdapterLinkSupervisionState = .standby,
        linkState: AdapterLinkState? = nil
    ) {
        let availability = DefaultAdapterAvailability(
            preference: settingsState.defaultAdapterPreference,
            detectedAdapter: settingsState.selectedAdapters[.primary]
        )
        defaultAdapterAvailability = availability
        self.supervisionState = supervisionState
        self.linkState = linkState
        screen = HomeScreenState(
            defaultAdapterAvailability: availability,
            connectionEndpoint: availability.connectionEndpoint,
            telemetry: liveTelemetryState,
            activeSession: activeSession,
            vehicles: vehicles,
            supervisionState: supervisionState,
            defaultAdapterTransport: settingsState.defaultAdapterPreference?.connectionTransport,
            linkState: linkState
        )
    }
}
#endif
