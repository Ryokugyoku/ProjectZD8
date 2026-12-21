import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AdapterSlotSettingsStatus` の接続方式バッジ・プライマリー常駐状態・Classic 注記・セカンダリー制約を検証します。
@MainActor
final class AdapterSlotSettingsStatusTests: XCTestCase {
    private typealias SupervisionFixture = AdapterLinkSupervisionFixtures

    /// `.empty` と直接イニシャライザが受け取った値をそのまま保持することを検証します。
    ///
    /// 責務: 空状態の既定値と値保持イニシャライザの正確性を確かめます。
    func testEmptyAndDirectInitializerPreserveValues() {
        XCTAssertNil(AdapterSlotSettingsStatus.empty.transportBadgeKey)
        XCTAssertNil(AdapterSlotSettingsStatus.empty.statusKey)
        XCTAssertNil(AdapterSlotSettingsStatus.empty.statusSymbol)
        XCTAssertEqual(AdapterSlotSettingsStatus.empty.statusTone, .neutral)

        let custom = AdapterSlotSettingsStatus(
            transportBadgeKey: "device_connection.transport.ble",
            statusKey: "home.connection_status.link_connecting",
            statusSymbol: "dot.radiowaves.left.and.right",
            statusTone: .accent
        )
        XCTAssertEqual(custom.transportBadgeKey, "device_connection.transport.ble")
        XCTAssertEqual(custom.statusKey, "home.connection_status.link_connecting")
        XCTAssertEqual(custom.statusSymbol, "dot.radiowaves.left.and.right")
        XCTAssertEqual(custom.statusTone, .accent)
    }

    /// 選択済みも保存済み既定設定もないスロットは `.empty` を返すことを検証します。
    ///
    /// 責務: 未設定スロットでバッジ・状態表示ともに出ないことを確かめます。
    func testUnconfiguredSlotReturnsEmpty() {
        for slot in AdapterConnectionRole.allCases {
            let status = AdapterSlotSettingsStatus(
                slot: slot,
                selectedAdapters: [:],
                defaultAdapterPreference: nil,
                supervisionState: .initializing(linkReadyAt: SupervisionFixture.referenceDate),
                linkState: .connecting
            )
            XCTAssertEqual(status, .empty, "\(slot)")
        }
    }

    /// セカンダリースロットは接続方式バッジのみを表示し、プライマリー用の常駐状態・注記を出さないことを検証します。
    ///
    /// 責務: スロット境界（`slot == .primary` ガード）および `selectedAdapters[.secondary]` の優先を確認します。
    func testSecondarySlotShowsTransportBadgeOnlyWithoutPrimaryStatus() {
        let cases: [(AdapterTransportMode, OBDConnectionEndpoint.Transport, String)] = [
            (.bluetooth, .bluetoothLowEnergy, "device_connection.transport.ble"),
            (.bluetooth, .bluetoothClassic, "device_connection.transport.bluetooth_classic"),
            (.usb, .serial, "device_connection.transport.usb_serial")
        ]

        for (mode, transport, expectedBadgeKey) in cases {
            let secondary = makeAdapter(id: "sec-\(transport)", transportMode: mode, connectionTransport: transport)
            let status = AdapterSlotSettingsStatus(
                slot: .secondary,
                selectedAdapters: [.secondary: secondary],
                defaultAdapterPreference: SupervisionFixture.blePreference,
                supervisionState: .confirmingVehicle(SupervisionFixture.confirmation(phase: .probing)),
                linkState: .connecting
            )

            XCTAssertEqual(status.transportBadgeKey, expectedBadgeKey, "\(transport)")
            XCTAssertNil(status.statusKey, "\(transport)")
            XCTAssertNil(status.statusSymbol, "\(transport)")
            XCTAssertEqual(status.statusTone, .neutral, "\(transport)")
        }
    }

    /// プライマリーでも USB シリアルとデモ BLE は接続方式バッジのみを返し、常駐状態を出さないことを検証します。
    ///
    /// 責務: 非実機 BLE（`.serial` および `isDemoAdapter == true`）での常駐ステータス非表示を確認します。
    func testPrimarySerialAndDemoBLEReturnBadgeWithoutResidentStatus() {
        let usbAdapter = makeAdapter(id: "usb", transportMode: .usb, connectionTransport: .serial)
        let usbStatus = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [.primary: usbAdapter],
            defaultAdapterPreference: SupervisionFixture.serialPreference,
            supervisionState: .initializing(linkReadyAt: SupervisionFixture.referenceDate),
            linkState: .ready
        )
        XCTAssertEqual(usbStatus.transportBadgeKey, "device_connection.transport.usb_serial")
        XCTAssertNil(usbStatus.statusKey)
        XCTAssertNil(usbStatus.statusSymbol)
        XCTAssertEqual(usbStatus.statusTone, .neutral)

        let demoAdapter = DemoOBDAdapter.bluetoothCandidate
        let demoStatus = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [.primary: demoAdapter],
            defaultAdapterPreference: DefaultAdapterPreference(adapter: demoAdapter),
            supervisionState: .standby,
            linkState: .awaitingPeripheral
        )
        XCTAssertEqual(demoStatus.transportBadgeKey, "device_connection.transport.ble")
        XCTAssertNil(demoStatus.statusKey)
        XCTAssertNil(demoStatus.statusSymbol)
        XCTAssertEqual(demoStatus.statusTone, .neutral)
    }

    /// Bluetooth Classic プライマリーも BLE と同様に常駐監視・リンク状態を表示し、`.idle` 時のみ検出有無へフォールバックします。
    ///
    /// 責務: Classic 設定時のバッジ・監視状態・リンク状態（`.awaitingPeripheral` / `.ready`）・`.idle` フォールバックを確かめます。
    func testPrimaryClassicUsesResidentSupervisionAndLinkStatus() {
        let classic = makeAdapter(
            id: "classic",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            systemIdentifier: "external-accessory:42"
        )
        let preference = DefaultAdapterPreference(adapter: classic)

        let initializing = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [.primary: classic],
            defaultAdapterPreference: preference,
            supervisionState: .initializing(linkReadyAt: SupervisionFixture.referenceDate),
            linkState: .ready
        )
        XCTAssertEqual(initializing.transportBadgeKey, "device_connection.transport.bluetooth_classic")
        XCTAssertEqual(initializing.statusKey, "home.connection_status.initializing")
        XCTAssertEqual(initializing.statusSymbol, "antenna.radiowaves.left.and.right")
        XCTAssertEqual(initializing.statusTone, .accent)

        let awaiting = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [:],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .awaitingPeripheral
        )
        XCTAssertEqual(awaiting.statusKey, "home.connection_status.awaiting_peripheral")
        XCTAssertEqual(awaiting.statusTone, .accent)

        let ready = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [.primary: classic],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .ready
        )
        XCTAssertEqual(ready.statusKey, "home.adapter.detected")
        XCTAssertEqual(ready.statusSymbol, "checkmark.circle.fill")
        XCTAssertEqual(ready.statusTone, .connected)

        let idleDetected = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [.primary: classic],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .idle
        )
        XCTAssertEqual(idleDetected.statusKey, "home.adapter.detected")
        XCTAssertEqual(idleDetected.statusTone, .neutral)

        let idleMissing = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [:],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .idle
        )
        XCTAssertEqual(idleMissing.statusKey, "home.adapter.not_detected")
        XCTAssertEqual(idleMissing.statusTone, .neutral)
    }

    /// 実機 BLE プライマリーは非待機中の監視状態を常駐リンク状態より優先して表示することを検証します。
    ///
    /// 責務: `supervisionState != .standby` の各段階で `HomeConnectionStatus.standbyPresentation` と一致することを確認します。
    func testPrimaryBLEPrioritizesNonStandbySupervisionState() {
        let preference = SupervisionFixture.blePreference
        let selected = makeAdapter(
            id: preference.adapterID,
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            systemIdentifier: preference.systemIdentifier
        )

        let cases: [(AdapterLinkSupervisionState, String, String, HomeConnectionStatus.Tone)] = [
            (.initializing(linkReadyAt: SupervisionFixture.referenceDate), "home.connection_status.initializing", "antenna.radiowaves.left.and.right", .accent),
            (.confirmingVehicle(SupervisionFixture.confirmation(phase: .probing)), "home.connection_status.confirming_vehicle", "magnifyingglass", .accent),
            (.recording(SupervisionFixture.detectedVehicle), "home.connection_status.connecting", "dot.radiowaves.left.and.right", .accent),
            (.heldAfterUserStop(.awaitingStart), "home.connection_status.held_after_user_stop", "hand.raised.fill", .warning)
        ]

        for (supervisionState, expectedKey, expectedSymbol, expectedTone) in cases {
            let status = AdapterSlotSettingsStatus(
                slot: .primary,
                selectedAdapters: [.primary: selected],
                defaultAdapterPreference: preference,
                supervisionState: supervisionState,
                linkState: .ready
            )
            XCTAssertEqual(status.transportBadgeKey, "device_connection.transport.ble", "\(supervisionState)")
            XCTAssertEqual(status.statusKey, expectedKey, "\(supervisionState)")
            XCTAssertEqual(status.statusSymbol, expectedSymbol, "\(supervisionState)")
            XCTAssertEqual(status.statusTone, expectedTone, "\(supervisionState)")
        }
    }

    /// 監視が待機中の実機 BLE プライマリーは非 `.idle` の常駐リンク状態を優先し、`.idle` 時のみ検出有無へフォールバックします。
    ///
    /// 責務: `linkPresentation` 反映（`.awaitingPeripheral`・`.ready`・`.disconnected`）および `.idle` フォールバックを確かめます。
    func testPrimaryBLEUsesLinkPresentationWhenStandbyAndFallsBackWhenIdle() {
        let preference = SupervisionFixture.blePreference
        let selected = makeAdapter(
            id: preference.adapterID,
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            systemIdentifier: preference.systemIdentifier
        )

        let awaiting = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [:],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .awaitingPeripheral
        )
        XCTAssertEqual(awaiting.statusKey, "home.connection_status.awaiting_peripheral")
        XCTAssertEqual(awaiting.statusTone, .accent)

        let ready = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [.primary: selected],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .ready
        )
        XCTAssertEqual(ready.statusKey, "home.adapter.detected")
        XCTAssertEqual(ready.statusSymbol, "checkmark.circle.fill")
        XCTAssertEqual(ready.statusTone, .connected)

        let poweredOff = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [:],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .disconnected(.bluetoothPoweredOff)
        )
        XCTAssertEqual(poweredOff.statusKey, "home.connection_status.disconnected.bluetooth_powered_off")
        XCTAssertEqual(poweredOff.statusSymbol, "bolt.slash.fill")
        XCTAssertEqual(poweredOff.statusTone, .warning)

        let idleDetected = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [.primary: selected],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .idle
        )
        XCTAssertEqual(idleDetected.statusKey, "home.adapter.detected")
        XCTAssertEqual(idleDetected.statusTone, .neutral)

        let idleMissing = AdapterSlotSettingsStatus(
            slot: .primary,
            selectedAdapters: [:],
            defaultAdapterPreference: preference,
            supervisionState: .standby,
            linkState: .idle
        )
        XCTAssertEqual(idleMissing.statusKey, "home.adapter.not_detected")
        XCTAssertEqual(idleMissing.statusTone, .neutral)
    }

    private func makeAdapter(
        id: String,
        transportMode: AdapterTransportMode,
        connectionTransport: OBDConnectionEndpoint.Transport,
        systemIdentifier: String? = nil
    ) -> DiscoveredAdapter {
        DiscoveredAdapter(
            id: id,
            transportMode: transportMode,
            connectionTransport: connectionTransport,
            displayName: "Adapter \(id)",
            systemIdentifier: systemIdentifier ?? id,
            isConnected: false
        )
    }
}
