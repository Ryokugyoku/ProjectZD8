#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// iOS HOMEのアダプター表示状態と、共通のホーム表示状態への変換を検証します。
@MainActor
final class IOSHomeStateTests: XCTestCase {
    private typealias Fixture = HomeScreenTestFixture

    /// デフォルト未設定時に設定を要求する状態となることを検証します。
    ///
    /// 責務: 空のiOS設定状態がHOMEでデフォルト未設定として表現され、カードが設定操作を出すことを確認します。
    func testEmptySettingsRequireDefaultAdapterSetup() {
        let state = IOSHomeState(settingsState: IOSSettingsState())

        XCTAssertEqual(state.defaultAdapterAvailability, .notConfigured)
        XCTAssertEqual(state.screen.layout, .adapterSetup)
        XCTAssertNil(state.screen.sessionHeader)
        XCTAssertEqual(state.screen.adapterCard.primaryAction, .setupAdapter)
    }

    /// 保存済みデフォルトと検出済みプライマリーが一致する状態を検証します。
    ///
    /// 責務: iOSの保存設定と検出結果の一致がHOMEの検出済み表示へ変換されることを確認します。
    func testMatchingPrimaryAdapterIsPresentedAsDetectedDefault() {
        let adapter = DiscoveredAdapter(
            id: "saved",
            transportMode: .bluetooth,
            displayName: "Saved Adapter",
            systemIdentifier: "saved",
            isConnected: false
        )

        let state = IOSHomeState(settingsState: settings(saved: adapter, detected: adapter))

        XCTAssertTrue(state.defaultAdapterAvailability.hasDefaultAdapter)
        XCTAssertEqual(state.defaultAdapterAvailability.displayName, "Saved Adapter")
        XCTAssertTrue(state.defaultAdapterAvailability.isDetected)
        XCTAssertEqual(state.screen.adapterCard.adapterName, "Saved Adapter")
        XCTAssertTrue(state.screen.adapterCard.isDetected)
    }

    /// Bluetoothデモを保存・検出したHOMEが接続終端をカードの接続操作へ渡すことを検証します。
    ///
    /// 責務: iOSの接続先が `defaultAdapterAvailability.connectionEndpoint` のまま `screen` の接続操作になることを確認します。
    func testSelectedBluetoothDemoExposesConnectionEndpoint() {
        let adapter = DemoOBDAdapter.bluetoothCandidate

        let state = IOSHomeState(settingsState: settings(saved: adapter, detected: adapter))

        let expected = OBDConnectionEndpoint(adapter: adapter)
        XCTAssertEqual(state.defaultAdapterAvailability.connectionEndpoint, expected)
        XCTAssertEqual(state.defaultAdapterAvailability.connectionEndpoint?.transport, .bluetoothLowEnergy)
        XCTAssertEqual(state.defaultAdapterAvailability.connectionEndpoint?.systemIdentifier, adapter.systemIdentifier)
        XCTAssertEqual(state.screen.adapterCard.primaryAction, .connect(expected))
    }

    /// 保存済み候補が現在未検出ならBluetooth接続終端を公開せず、設定操作を出します。
    ///
    /// 責務: 保存設定だけが残るiOS状態を再設定が必要な接続不能状態へ変換することを確認します。
    func testSavedButUndetectedAdapterDoesNotExposeConnectionEndpoint() {
        let adapter = DiscoveredAdapter(
            id: "saved",
            transportMode: .bluetooth,
            displayName: "Saved Adapter",
            systemIdentifier: "stale",
            isConnected: false
        )

        let state = IOSHomeState(settingsState: settings(saved: adapter, detected: nil))

        XCTAssertEqual(state.defaultAdapterAvailability, .notDetected(displayName: "Saved Adapter"))
        XCTAssertNil(state.defaultAdapterAvailability.connectionEndpoint)
        XCTAssertEqual(state.screen.adapterCard.primaryAction, .setupAdapter)
    }

    /// PID取得中はHOMEが接続中の配置になり、記録中のセッションと登録車両を見出しに出すことを検証します。
    ///
    /// 責務: 取得段階・`activeSession`・`vehicles` が `screen.sessionHeader` に反映されることを確認します。
    func testReadingTelemetryPresentsConnectedSessionHeader() throws {
        let vehicleID = VehicleID()

        let state = IOSHomeState(
            settingsState: IOSSettingsState(),
            liveTelemetryState: Fixture.telemetry(phase: .reading, vehicle: .registered(vehicleID, vehicleModelCode: nil)),
            activeSession: Fixture.session(),
            vehicles: [Fixture.vehicle(id: vehicleID, name: "BRZ")]
        )

        XCTAssertEqual(state.screen.layout, .connectedSession)
        let header = try XCTUnwrap(state.screen.sessionHeader)
        XCTAssertEqual(header.vehicle, .named("BRZ"))
        XCTAssertEqual(header.recording, .recording(startedAt: Fixture.startedAt))
        XCTAssertTrue(header.isDisconnectEnabled)
    }

    /// 通信資源の終了中は接続中の配置のまま切断操作を無効にすることを検証します。
    ///
    /// 責務: 終了段階が `sessionHeader.isDisconnectEnabled == false` に変換され、記録のないセッションを記録中と偽らないことを確認します。
    func testStoppingTelemetryDisablesDisconnect() throws {
        let state = IOSHomeState(
            settingsState: IOSSettingsState(),
            liveTelemetryState: Fixture.telemetry(phase: .stopping, vehicle: .unregistered)
        )

        XCTAssertEqual(state.screen.layout, .connectedSession)
        let header = try XCTUnwrap(state.screen.sessionHeader)
        XCTAssertFalse(header.isDisconnectEnabled)
        XCTAssertEqual(header.vehicle, .unregistered)
        XCTAssertEqual(header.recording, .notRecording)
    }

    /// 待機中は記録中のセッションがあってもアダプター設定の配置で見出しを出さないことを検証します。
    ///
    /// 責務: 接続していない段階で `sessionHeader` が `nil` になることを確認します。
    func testIdleTelemetryKeepsAdapterSetupLayout() {
        let state = IOSHomeState(
            settingsState: IOSSettingsState(),
            liveTelemetryState: Fixture.telemetry(phase: .idle),
            activeSession: Fixture.session(vehicleName: "BRZ")
        )

        XCTAssertEqual(state.screen.layout, .adapterSetup)
        XCTAssertNil(state.screen.sessionHeader)
        XCTAssertEqual(state.supervisionState, .standby)
    }

    /// 常駐監視状態が `IOSHomeState` から `connectionStatus` と `adapterCard` へ反映されることを検証します。
    ///
    /// 責務: ユーザー停止保持中・車両検知・記録要求中の各 `supervisionState` が未接続時の表示状態へ正しく伝播し、`isVerifiedConnected` が偽であることを確認します。
    func testSupervisionStatePropagatesToConnectionStatusAndAdapterCard() {
        let adapter = DemoOBDAdapter.bluetoothCandidate
        let held = IOSHomeState(
            settingsState: settings(saved: adapter, detected: adapter),
            liveTelemetryState: Fixture.telemetry(phase: .idle),
            supervisionState: .heldAfterUserStop(.awaitingStart)
        )

        XCTAssertEqual(held.supervisionState, .heldAfterUserStop(.awaitingStart))
        XCTAssertEqual(held.connectionStatus.kind, .heldAfterUserStop)
        XCTAssertEqual(held.connectionStatus.tone, .warning)
        XCTAssertFalse(held.connectionStatus.isVerifiedConnected)
        XCTAssertEqual(held.screen.adapterCard.connectionKind, .heldAfterUserStop)
        XCTAssertEqual(held.screen.adapterCard.statusKey, "home.connection_status.held_after_user_stop")

        let detected = IOSHomeState(
            settingsState: settings(saved: adapter, detected: adapter),
            liveTelemetryState: Fixture.telemetry(phase: .idle),
            supervisionState: .vehicleDetected(AdapterLinkSupervisionFixtures.detectedVehicle, phase: .awaitingRecordingStart)
        )
        XCTAssertEqual(detected.connectionStatus.kind, .awaitingRecordingStart)
        XCTAssertEqual(detected.connectionStatus.tone, .accent)
        XCTAssertFalse(detected.connectionStatus.isVerifiedConnected)
        XCTAssertEqual(detected.screen.adapterCard.statusKey, "home.connection_status.awaiting_recording_start")
    }

    /// `connectionStatus.isVerifiedConnected` は `.loaded` の時だけ真になることを検証します。
    ///
    /// 責務: 読取中・一時停止中・切断中および常駐記録状態では確認済み接続とみなさないことを確認します。
    func testConnectionStatusIsVerifiedConnectedOnlyWhenLoaded() {
        let loaded = IOSHomeState(
            settingsState: IOSSettingsState(),
            liveTelemetryState: Fixture.telemetry(phase: .loaded)
        )
        XCTAssertEqual(loaded.connectionStatus.kind, .connected)
        XCTAssertTrue(loaded.connectionStatus.isVerifiedConnected)

        for phase in [LiveTelemetryState.Phase.reading, .paused, .stopping] {
            let state = IOSHomeState(
                settingsState: IOSSettingsState(),
                liveTelemetryState: Fixture.telemetry(phase: phase)
            )
            XCTAssertFalse(state.connectionStatus.isVerifiedConnected, "\(phase)")
        }

        let recordingSupervision = IOSHomeState(
            settingsState: IOSSettingsState(),
            liveTelemetryState: Fixture.telemetry(phase: .idle),
            supervisionState: .recording(AdapterLinkSupervisionFixtures.detectedVehicle)
        )
        XCTAssertEqual(recordingSupervision.connectionStatus.kind, .connecting)
        XCTAssertFalse(recordingSupervision.connectionStatus.isVerifiedConnected)
    }

    /// ナビゲーションバー右端ツールバー項目の表示内容と操作が全接続状態で一意かつ正確であることを検証します。
    ///
    /// 責務: 接続中・切断中・未接続検出済み・未設定それぞれの `toolbarItem`（タイトル・記号・破壊色・有効可否・識別子・操作）を確認します。
    func testToolbarItemReflectsConnectionAndAdapterAvailability() {
        for phase in [LiveTelemetryState.Phase.reading, .loaded, .paused] {
            let active = IOSHomeState(
                settingsState: IOSSettingsState(),
                liveTelemetryState: Fixture.telemetry(phase: phase)
            )
            XCTAssertEqual(
                active.toolbarItem,
                IOSHomeState.ToolbarItemContent(
                    titleKey: "home.toolbar.disconnect",
                    symbolName: "stop.circle.fill",
                    isDestructive: true,
                    isEnabled: true,
                    accessibilityIdentifier: "ios-home-disconnect",
                    action: .vehicleDisconnectionRequested
                ),
                "\(phase)"
            )
        }

        let stopping = IOSHomeState(
            settingsState: IOSSettingsState(),
            liveTelemetryState: Fixture.telemetry(phase: .stopping)
        )
        XCTAssertEqual(stopping.toolbarItem.accessibilityIdentifier, "ios-home-disconnect")
        XCTAssertFalse(stopping.toolbarItem.isEnabled)
        XCTAssertNil(stopping.toolbarItem.action)

        let adapter = DemoOBDAdapter.bluetoothCandidate
        let endpoint = OBDConnectionEndpoint(adapter: adapter)
        let ready = IOSHomeState(settingsState: settings(saved: adapter, detected: adapter))
        XCTAssertEqual(
            ready.toolbarItem,
            IOSHomeState.ToolbarItemContent(
                titleKey: "home.toolbar.connect",
                symbolName: "antenna.radiowaves.left.and.right",
                isDestructive: false,
                isEnabled: true,
                accessibilityIdentifier: "ios-home-toolbar-action",
                action: .vehicleConnectionRequested(endpoint)
            )
        )

        let notDetected = IOSHomeState(settingsState: settings(saved: adapter, detected: nil))
        let notConfigured = IOSHomeState(settingsState: IOSSettingsState())
        for setupState in [notDetected, notConfigured] {
            XCTAssertEqual(
                setupState.toolbarItem,
                IOSHomeState.ToolbarItemContent(
                    titleKey: "home.toolbar.setup_adapter",
                    symbolName: "slider.horizontal.3",
                    isDestructive: false,
                    isEnabled: true,
                    accessibilityIdentifier: "ios-home-toolbar-action",
                    action: .adapterSetupRequested
                )
            )
        }
    }

    /// 保存済みと検出済みのアダプターを指定したiOS設定状態を作ります。
    ///
    /// 責務: デフォルト設定とプライマリーの検出結果を揃えた設定状態を返します。
    /// - Parameters:
    ///   - saved: デフォルトとして保存するアダプター。
    ///   - detected: プライマリーとして検出済みのアダプター。未検出なら `nil`。
    /// - Returns: 作った設定状態。
    private func settings(saved: DiscoveredAdapter, detected: DiscoveredAdapter?) -> IOSSettingsState {
        var settingsState = IOSSettingsState()
        settingsState.defaultAdapterPreference = DefaultAdapterPreference(adapter: saved)
        settingsState.selectedAdapters[.primary] = detected
        return settingsState
    }

    /// 既定アダプターの接続方式と常駐リンク状態が `IOSHomeState` から `screen` へ伝播することを検証します。
    ///
    /// 責務: Classic および BLE の常駐リンク状態と方式バッジの `IOSHomeState` 経由反映を確かめます。
    func testTransportAndLinkStatePropagateToScreen() {
        let classic = DiscoveredAdapter(
            id: "classic",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42",
            isConnected: false
        )
        let classicIdleHome = IOSHomeState(
            settingsState: settings(saved: classic, detected: nil),
            liveTelemetryState: Fixture.telemetry(phase: .idle),
            supervisionState: .standby,
            linkState: .idle
        )
        XCTAssertEqual(classicIdleHome.connectionStatus.statusKey, "home.adapter.not_detected")
        XCTAssertEqual(classicIdleHome.screen.adapterCard.transportBadgeKey, "device_connection.transport.bluetooth_classic")
        XCTAssertNil(classicIdleHome.screen.adapterCard.transportNoticeKey)

        let classicConnectingHome = IOSHomeState(
            settingsState: settings(saved: classic, detected: nil),
            liveTelemetryState: Fixture.telemetry(phase: .idle),
            supervisionState: .standby,
            linkState: .connecting
        )
        XCTAssertEqual(classicConnectingHome.connectionStatus.kind, .connecting)
        XCTAssertEqual(classicConnectingHome.connectionStatus.statusKey, "home.connection_status.link_connecting")
        XCTAssertEqual(classicConnectingHome.screen.adapterCard.transportBadgeKey, "device_connection.transport.bluetooth_classic")
        XCTAssertNil(classicConnectingHome.screen.adapterCard.transportNoticeKey)

        let ble = DiscoveredAdapter(
            id: "ble",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "OBDLink CX",
            systemIdentifier: "6F1D2C3B-4A59-4E68-8D7C-0123456789AB",
            isConnected: false
        )
        let bleHome = IOSHomeState(
            settingsState: settings(saved: ble, detected: nil),
            liveTelemetryState: Fixture.telemetry(phase: .idle),
            supervisionState: .standby,
            linkState: .connecting
        )
        XCTAssertEqual(bleHome.linkState, .connecting)
        XCTAssertEqual(bleHome.connectionStatus.kind, .connecting)
        XCTAssertEqual(bleHome.connectionStatus.statusKey, "home.connection_status.link_connecting")
        XCTAssertEqual(bleHome.screen.adapterCard.transportBadgeKey, "device_connection.transport.ble")
    }
}
#endif
