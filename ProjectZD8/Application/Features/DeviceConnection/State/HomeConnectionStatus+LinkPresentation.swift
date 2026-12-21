import ZD8Domain
/// `HomeConnectionStatus` における接続方式バッジと常駐リンク（BLE / Bluetooth Classic）状態・停止理由の表示表現解決です。
extension HomeConnectionStatus {
    /// 接続方式を表す表示用バッジのローカライズキーを返します。
    ///
    /// 責務: 物理通信方式をホームカードと設定行で共有するバッジ文言キーへ変換します。
    /// - Parameter transport: 物理通信方式。
    /// - Returns: 対応するローカライズキー。
    nonisolated static func transportBadgeKey(for transport: OBDConnectionEndpoint.Transport) -> String {
        switch transport {
        case .bluetoothLowEnergy:
            "device_connection.transport.ble"
        case .bluetoothClassic:
            "device_connection.transport.bluetooth_classic"
        case .serial:
            "device_connection.transport.usb_serial"
        }
    }

    /// 常駐リンク（BLE / Bluetooth Classic）の現在状態に対応する表示表現を返します。
    ///
    /// 責務: `.idle` を除く `AdapterLinkState` 各段階を文言キー・シンボル・色調へ変換します。
    /// - Parameter linkState: 常駐リンクの現在状態。
    /// - Returns: `.idle` 時は `nil`、それ以外は対応する表示表現。
    nonisolated static func linkPresentation(for linkState: AdapterLinkState) -> Presentation? {
        switch linkState {
        case .idle:
            return nil
        case .awaitingPeripheral:
            return Presentation(
                kind: .adapterNotDetected,
                statusKey: "home.connection_status.awaiting_peripheral",
                symbolName: "dot.radiowaves.left.and.right",
                tone: .accent
            )
        case .connecting:
            return Presentation(
                kind: .connecting,
                statusKey: "home.connection_status.link_connecting",
                symbolName: "dot.radiowaves.left.and.right",
                tone: .accent
            )
        case .discovering:
            return Presentation(
                kind: .initializing,
                statusKey: "home.connection_status.link_discovering",
                symbolName: "antenna.radiowaves.left.and.right",
                tone: .accent
            )
        case .ready:
            return Presentation(
                kind: .readyToConnect,
                statusKey: "home.adapter.detected",
                symbolName: "checkmark.circle.fill",
                tone: .connected
            )
        case let .disconnected(reason):
            return disconnectedPresentation(for: reason)
        }
    }

    /// 常駐リンク（BLE / Bluetooth Classic）の切断・停止理由に対応する表示表現を返します。
    ///
    /// 責務: 許可/電源/終端系と一時的切断/タイムアウト系を小関数へ振り分け、全理由を区別した表示を返します。
    nonisolated private static func disconnectedPresentation(
        for reason: AdapterLinkDisconnectReason
    ) -> Presentation {
        if let environmentOrTerminal = environmentOrTerminalDisconnectedPresentation(for: reason) {
            return environmentOrTerminal
        }
        return transientDisconnectedPresentation(for: reason)
    }

    /// Bluetooth環境起因または終端の切断理由に対応する表示表現を返します。
    ///
    /// 責務: 電源OFF・権限・非対応・UART不一致・識別子不正・再試行上限超過を分類します。
    nonisolated private static func environmentOrTerminalDisconnectedPresentation(
        for reason: AdapterLinkDisconnectReason
    ) -> Presentation? {
        switch reason {
        case .bluetoothPoweredOff:
            Presentation(
                kind: .adapterNotDetected,
                statusKey: "home.connection_status.disconnected.bluetooth_powered_off",
                symbolName: "bolt.slash.fill",
                tone: .warning
            )
        case .bluetoothUnauthorized:
            Presentation(
                kind: .adapterNotDetected,
                statusKey: "home.connection_status.disconnected.bluetooth_unauthorized",
                symbolName: "lock.slash.fill",
                tone: .warning
            )
        case .bluetoothUnsupported:
            Presentation(
                kind: .adapterNotDetected,
                statusKey: "home.connection_status.disconnected.bluetooth_unsupported",
                symbolName: "exclamationmark.triangle.fill",
                tone: .warning
            )
        case .unknownUARTProfile:
            Presentation(
                kind: .adapterNotDetected,
                statusKey: "home.connection_status.disconnected.unknown_uart_profile",
                symbolName: "exclamationmark.triangle.fill",
                tone: .warning
            )
        case .invalidIdentifier:
            Presentation(
                kind: .adapterNotDetected,
                statusKey: "home.connection_status.disconnected.invalid_identifier",
                symbolName: "exclamationmark.triangle.fill",
                tone: .warning
            )
        case .retryLimitExceeded:
            Presentation(
                kind: .confirmationPaused,
                statusKey: "home.connection_status.disconnected.retry_limit_exceeded",
                symbolName: "pause.circle.fill",
                tone: .warning
            )
        case .peripheralDisconnected, .connectionFailed, .discoveryFailed, .discoveryTimedOut, .writeTimedOut:
            nil
        }
    }

    /// 一時的な切断・失敗・タイムアウトの理由に対応する表示表現を返します。
    ///
    /// 責務: 自動再接続対象となる切断・接続失敗・探索失敗・タイムアウト理由を分類します。
    nonisolated private static func transientDisconnectedPresentation(
        for reason: AdapterLinkDisconnectReason
    ) -> Presentation {
        switch reason {
        case .peripheralDisconnected:
            Presentation(
                kind: .recovering,
                statusKey: "home.connection_status.disconnected.peripheral_disconnected",
                symbolName: "arrow.clockwise.circle.fill",
                tone: .warning
            )
        case .connectionFailed:
            Presentation(
                kind: .recovering,
                statusKey: "home.connection_status.disconnected.connection_failed",
                symbolName: "arrow.clockwise.circle.fill",
                tone: .warning
            )
        case .discoveryFailed:
            Presentation(
                kind: .recovering,
                statusKey: "home.connection_status.disconnected.discovery_failed",
                symbolName: "arrow.clockwise.circle.fill",
                tone: .warning
            )
        case .discoveryTimedOut:
            Presentation(
                kind: .recovering,
                statusKey: "home.connection_status.disconnected.discovery_timed_out",
                symbolName: "clock.badge.exclamationmark.fill",
                tone: .warning
            )
        case .writeTimedOut:
            Presentation(
                kind: .recovering,
                statusKey: "home.connection_status.disconnected.write_timed_out",
                symbolName: "clock.badge.exclamationmark.fill",
                tone: .warning
            )
        case .bluetoothPoweredOff, .bluetoothUnauthorized, .bluetoothUnsupported,
             .unknownUARTProfile, .invalidIdentifier, .retryLimitExceeded:
            Presentation(
                kind: .recovering,
                statusKey: "home.connection_status.recovering",
                symbolName: "arrow.clockwise.circle.fill",
                tone: .warning
            )
        }
    }
}
