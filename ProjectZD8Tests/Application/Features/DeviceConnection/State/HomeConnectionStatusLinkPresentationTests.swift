import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `HomeConnectionStatus` の接続方式バッジ、常駐 BLE リンク状態・全切断理由表現、Classic 手動専用表示を検証します。
@MainActor
final class HomeConnectionStatusLinkPresentationTests: XCTestCase {
    private typealias Fixture = HomeScreenTestFixture

    /// 全物理接続方式のバッジローカライズキーが一意に解決されることを検証します。
    ///
    /// 責務: `.bluetoothLowEnergy` / `.bluetoothClassic` / `.serial` のバッジキーを確かめます。
    func testTransportBadgeKeyForAllTransports() {
        XCTAssertEqual(HomeConnectionStatus.transportBadgeKey(for: .bluetoothLowEnergy), "device_connection.transport.ble")
        XCTAssertEqual(HomeConnectionStatus.transportBadgeKey(for: .bluetoothClassic), "device_connection.transport.bluetooth_classic")
        XCTAssertEqual(HomeConnectionStatus.transportBadgeKey(for: .serial), "device_connection.transport.usb_serial")
    }

    /// `linkPresentation(for:)` が `.idle` を `nil`、各進行中・`.ready` 状態を正しい種別・色調へ変換することを検証します。
    ///
    /// 責務: `.idle` / `.awaitingPeripheral` / `.connecting` / `.discovering` / `.ready` の全分岐を確かめます。
    func testLinkPresentationForIdleAndActiveLinkStates() {
        XCTAssertNil(HomeConnectionStatus.linkPresentation(for: .idle))

        XCTAssertEqual(
            HomeConnectionStatus.linkPresentation(for: .awaitingPeripheral),
            HomeConnectionStatus.Presentation(
                kind: .adapterNotDetected,
                statusKey: "home.connection_status.awaiting_peripheral",
                symbolName: "dot.radiowaves.left.and.right",
                tone: .accent
            )
        )
        XCTAssertEqual(
            HomeConnectionStatus.linkPresentation(for: .connecting),
            HomeConnectionStatus.Presentation(
                kind: .connecting,
                statusKey: "home.connection_status.link_connecting",
                symbolName: "dot.radiowaves.left.and.right",
                tone: .accent
            )
        )
        XCTAssertEqual(
            HomeConnectionStatus.linkPresentation(for: .discovering),
            HomeConnectionStatus.Presentation(
                kind: .initializing,
                statusKey: "home.connection_status.link_discovering",
                symbolName: "antenna.radiowaves.left.and.right",
                tone: .accent
            )
        )
        XCTAssertEqual(
            HomeConnectionStatus.linkPresentation(for: .ready),
            HomeConnectionStatus.Presentation(
                kind: .readyToConnect,
                statusKey: "home.adapter.detected",
                symbolName: "checkmark.circle.fill",
                tone: .connected
            )
        )
    }

    /// 11 種類すべての `AdapterLinkDisconnectReason` が個別の表示表現へ変換されることを検証します。
    ///
    /// 責務: 環境/終端系 6 種と一時的切断/タイムアウト系 5 種の `kind` / `statusKey` / `symbolName` / `tone` を網羅的に確かめます。
    func testLinkPresentationCoversAllDisconnectReasons() {
        let cases: [(AdapterLinkDisconnectReason, HomeConnectionStatus.Kind, String, String)] = [
            (.bluetoothPoweredOff, .adapterNotDetected, "home.connection_status.disconnected.bluetooth_powered_off", "bolt.slash.fill"),
            (.bluetoothUnauthorized, .adapterNotDetected, "home.connection_status.disconnected.bluetooth_unauthorized", "lock.slash.fill"),
            (.bluetoothUnsupported, .adapterNotDetected, "home.connection_status.disconnected.bluetooth_unsupported", "exclamationmark.triangle.fill"),
            (.unknownUARTProfile, .adapterNotDetected, "home.connection_status.disconnected.unknown_uart_profile", "exclamationmark.triangle.fill"),
            (.invalidIdentifier, .adapterNotDetected, "home.connection_status.disconnected.invalid_identifier", "exclamationmark.triangle.fill"),
            (.retryLimitExceeded, .confirmationPaused, "home.connection_status.disconnected.retry_limit_exceeded", "pause.circle.fill"),
            (
                .peripheralDisconnected(errorDescription: "drop"),
                .recovering,
                "home.connection_status.disconnected.peripheral_disconnected",
                "arrow.clockwise.circle.fill"
            ),
            (.connectionFailed(errorDescription: "err"), .recovering, "home.connection_status.disconnected.connection_failed", "arrow.clockwise.circle.fill"),
            (.discoveryFailed(errorDescription: "err"), .recovering, "home.connection_status.disconnected.discovery_failed", "arrow.clockwise.circle.fill"),
            (.discoveryTimedOut, .recovering, "home.connection_status.disconnected.discovery_timed_out", "clock.badge.exclamationmark.fill"),
            (.writeTimedOut, .recovering, "home.connection_status.disconnected.write_timed_out", "clock.badge.exclamationmark.fill")
        ]

        XCTAssertEqual(Set(cases.map(\.2)).count, 11)
        for (reason, expectedKind, expectedKey, expectedSymbol) in cases {
            let presentation = HomeConnectionStatus.linkPresentation(for: .disconnected(reason))
            XCTAssertEqual(presentation?.kind, expectedKind, "\(reason)")
            XCTAssertEqual(presentation?.statusKey, expectedKey, "\(reason)")
            XCTAssertEqual(presentation?.symbolName, expectedSymbol, "\(reason)")
            XCTAssertEqual(presentation?.tone, .warning, "\(reason)")
        }
    }

    /// Bluetooth Classic 登録時も BLE と同様に常駐リンク状態を反映し、`.idle` 時のみ検出有無へフォールバックすることを検証します。
    ///
    /// 責務: Classic での `.connecting`/`.awaitingPeripheral`/`.ready`/`.disconnected`/`.idle` 分岐を確かめます。
    func testStandbyPresentationForBluetoothClassic() {
        let detectedConnecting = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .detected(displayName: "OBDLink MX+", endpoint: Fixture.endpoint),
            linkState: .connecting,
            connectionTransport: .bluetoothClassic
        )
        XCTAssertEqual(detectedConnecting.kind, .connecting)
        XCTAssertEqual(detectedConnecting.statusKey, "home.connection_status.link_connecting")

        let detectedIdle = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .detected(displayName: "OBDLink MX+", endpoint: Fixture.endpoint),
            linkState: .idle,
            connectionTransport: .bluetoothClassic
        )
        XCTAssertEqual(detectedIdle.kind, .readyToConnect)
        XCTAssertEqual(detectedIdle.statusKey, "home.adapter.detected")
        XCTAssertEqual(detectedIdle.tone, .neutral)

        let notDetectedAwaiting = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .notDetected(displayName: "OBDLink MX+"),
            linkState: .awaitingPeripheral,
            connectionTransport: .bluetoothClassic
        )
        XCTAssertEqual(notDetectedAwaiting.kind, .adapterNotDetected)
        XCTAssertEqual(notDetectedAwaiting.statusKey, "home.connection_status.awaiting_peripheral")
        XCTAssertEqual(notDetectedAwaiting.tone, .accent)

        let notDetectedIdle = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .notDetected(displayName: "OBDLink MX+"),
            linkState: .idle,
            connectionTransport: .bluetoothClassic
        )
        XCTAssertEqual(notDetectedIdle.kind, .adapterNotDetected)
        XCTAssertEqual(notDetectedIdle.statusKey, "home.adapter.not_detected")
        XCTAssertEqual(notDetectedIdle.tone, .neutral)
    }

    /// BLE 登録時は検出済みでも `.connecting`/`.discovering` を反映し、未検出時は全非 `.idle` リンク状態を反映します。
    ///
    /// 責務: `detectedFallbackPresentation` と `notDetectedFallbackPresentation` の BLE 分岐を確かめます。
    func testStandbyPresentationForBluetoothLowEnergyWithLinkStates() {
        let detectedConnecting = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .detected(displayName: "OBDLink CX", endpoint: Fixture.endpoint),
            linkState: .connecting,
            connectionTransport: .bluetoothLowEnergy
        )
        XCTAssertEqual(detectedConnecting.kind, .connecting)
        XCTAssertEqual(detectedConnecting.statusKey, "home.connection_status.link_connecting")

        let detectedDiscovering = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .detected(displayName: "OBDLink CX", endpoint: Fixture.endpoint),
            linkState: .discovering,
            connectionTransport: .bluetoothLowEnergy
        )
        XCTAssertEqual(detectedDiscovering.kind, .initializing)
        XCTAssertEqual(detectedDiscovering.statusKey, "home.connection_status.link_discovering")

        let detectedReady = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .detected(displayName: "OBDLink CX", endpoint: Fixture.endpoint),
            linkState: .ready,
            connectionTransport: .bluetoothLowEnergy
        )
        XCTAssertEqual(detectedReady.kind, .readyToConnect)
        XCTAssertEqual(detectedReady.statusKey, "home.adapter.detected")
        XCTAssertEqual(detectedReady.tone, .neutral)

        let notDetectedAwaiting = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .notDetected(displayName: "OBDLink CX"),
            linkState: .awaitingPeripheral,
            connectionTransport: .bluetoothLowEnergy
        )
        XCTAssertEqual(notDetectedAwaiting.statusKey, "home.connection_status.awaiting_peripheral")
        XCTAssertEqual(notDetectedAwaiting.tone, .accent)

        let notDetectedIdle = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: .notDetected(displayName: "OBDLink CX"),
            linkState: .idle,
            connectionTransport: .bluetoothLowEnergy
        )
        XCTAssertEqual(notDetectedIdle.kind, .adapterNotDetected)
        XCTAssertEqual(notDetectedIdle.statusKey, "home.adapter.not_detected")
    }

    /// `HomeConnectionStatus.init` が非接続時に `defaultAdapterTransport`（BLE・Classic）と `linkState` を正しく反映することを検証します。
    ///
    /// 責務: イニシャライザから `resolvePresentation` への引数伝播を確かめます。
    func testHomeConnectionStatusInitPropagatesTransportAndLinkState() {
        let bleStatus = HomeConnectionStatus(
            telemetry: Fixture.telemetry(phase: .idle),
            defaultAdapterAvailability: .notDetected(displayName: "OBDLink CX"),
            connectionEndpoint: nil,
            supervisionState: .standby,
            defaultAdapterTransport: .bluetoothLowEnergy,
            linkState: .disconnected(.discoveryTimedOut)
        )

        XCTAssertEqual(bleStatus.kind, .recovering)
        XCTAssertEqual(bleStatus.statusKey, "home.connection_status.disconnected.discovery_timed_out")
        XCTAssertEqual(bleStatus.tone, .warning)
        XCTAssertEqual(bleStatus.toolbarAction, .setupAdapter)

        let classicStatus = HomeConnectionStatus(
            telemetry: Fixture.telemetry(phase: .idle),
            defaultAdapterAvailability: .notDetected(displayName: "OBDLink MX+"),
            connectionEndpoint: nil,
            supervisionState: .standby,
            defaultAdapterTransport: .bluetoothClassic,
            linkState: .disconnected(.peripheralDisconnected(errorDescription: nil))
        )

        XCTAssertEqual(classicStatus.kind, .recovering)
        XCTAssertEqual(classicStatus.statusKey, "home.connection_status.disconnected.peripheral_disconnected")
        XCTAssertEqual(classicStatus.tone, .warning)
        XCTAssertEqual(classicStatus.toolbarAction, .setupAdapter)
    }
}
