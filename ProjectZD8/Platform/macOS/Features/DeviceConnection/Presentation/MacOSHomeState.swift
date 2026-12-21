import ZD8Domain
#if os(macOS)
/// macOSホームの表示状態です。macOSの接続先の規則(USBに限る)だけを持ち、配置と内容は共通の `HomeScreenState` に任せます。
struct MacOSHomeState: Equatable {
    /// 統合ツールバーに配置する主要アクションの表示内容です。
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
        let action: MacOSHomeAction?
    }

    /// デフォルトアダプターの設定、未検出、接続可能を区別する共通状態です。
    let defaultAdapterAvailability: DefaultAdapterAvailability
    /// macOSで現在利用できるシリアル接続終端です。デフォルト設定に一致するUSBアダプターがある時だけ値を持ちます。
    let connectionEndpoint: OBDConnectionEndpoint?
    /// ホームの配置、統一接続ステータス、アダプターカード、セッション見出しの内容です。
    let screen: HomeScreenState

    /// state 裏付けに基づく統一接続ステータスです。
    var connectionStatus: HomeConnectionStatus {
        screen.connectionStatus
    }

    /// 統合ツールバーに配置する主要アクションの表示内容です。
    ///
    /// 責務: 統一接続ステータスのツールバー操作種別を macOS ツールバーボタンの表示仕様と操作へ変換します。
    var toolbarItem: ToolbarItemContent {
        switch screen.connectionStatus.toolbarAction {
        case let .disconnect(isEnabled):
            return ToolbarItemContent(
                titleKey: "home.toolbar.disconnect",
                symbolName: "stop.circle.fill",
                isDestructive: true,
                isEnabled: isEnabled,
                accessibilityIdentifier: "macos-home-disconnect",
                action: isEnabled ? .vehicleDisconnectionRequested : nil
            )
        case let .connect(endpoint):
            return ToolbarItemContent(
                titleKey: "home.toolbar.connect",
                symbolName: "antenna.radiowaves.left.and.right",
                isDestructive: false,
                isEnabled: endpoint != nil,
                accessibilityIdentifier: "macos-home-toolbar-action",
                action: endpoint.map { .vehicleConnectionRequested($0) }
            )
        case .setupAdapter:
            return ToolbarItemContent(
                titleKey: "home.toolbar.setup_adapter",
                symbolName: "slider.horizontal.3",
                isDestructive: false,
                isEnabled: true,
                accessibilityIdentifier: "macos-home-toolbar-action",
                action: .adapterSetupRequested
            )
        }
    }

    /// macOSの設定状態、PID取得状態、記録中のセッション、登録車両からホームの表示状態を作ります。
    ///
    /// 責務: macOSの設定状態をデフォルトアダプターの状態へ縮約し、USBに限る接続先の規則で共通のホーム表示状態を作ります。
    /// - Parameters:
    ///   - settingsState: 現在のmacOS設定表示状態。
    ///   - liveTelemetryState: 接続中かどうかと車両の判定に使うPID取得状態。
    ///   - activeSession: 記録中の接続セッション。記録していなければ `nil`。
    ///   - vehicles: 車両名の解決に使う登録車両。
    ///   - supervisionState: 常駐リンク監視の状態。macOS では通常 `nil`。
    init(
        settingsState: MacOSSettingsState,
        liveTelemetryState: LiveTelemetryState = .init(),
        activeSession: ConnectionSession? = nil,
        vehicles: [VehicleProfile] = [],
        supervisionState: AdapterLinkSupervisionState? = nil
    ) {
        let availability = DefaultAdapterAvailability(
            preference: settingsState.defaultAdapterPreference,
            detectedAdapter: settingsState.selectedAdapters[.primary]
        )
        let endpoint = Self.usbConnectionEndpoint(settingsState: settingsState)
        defaultAdapterAvailability = availability
        connectionEndpoint = endpoint
        screen = HomeScreenState(
            defaultAdapterAvailability: availability,
            connectionEndpoint: endpoint,
            telemetry: liveTelemetryState,
            activeSession: activeSession,
            vehicles: vehicles,
            supervisionState: supervisionState
        )
    }

    /// デフォルト設定に一致するUSBのプライマリーアダプターから接続先を作ります。
    ///
    /// 責務: macOSで接続できるのはUSB接続のアダプターだけという規則を接続先の有無へ反映します。
    /// - Parameter settingsState: 現在のmacOS設定表示状態。
    /// - Returns: 接続先。プライマリーがない、デフォルト設定と一致しない、USBでない場合は `nil`。
    private static func usbConnectionEndpoint(settingsState: MacOSSettingsState) -> OBDConnectionEndpoint? {
        guard
            let adapter = settingsState.selectedAdapters[.primary],
            settingsState.defaultAdapterPreference?.matches(adapter) == true,
            adapter.transportMode == .usb
        else { return nil }
        return OBDConnectionEndpoint(adapter: adapter)
    }
}
#endif
