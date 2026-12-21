import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `BLEAdapterLinkResidentDiscoveryState` が接続中の常駐アダプターを照合可能な候補へ変換することを検証します。
@MainActor
final class BLEAdapterLinkResidentDiscoveryStateTests: XCTestCase {
    /// `.ready` / `.discovering` / `.connecting` で `DefaultAdapterPreference.matches` 一致候補を返すことを検証します。
    ///
    /// 責務: 常駐リンクの接続中・探索中・接続試行中のみ接続候補が生成され、保存済み既定設定と一致することを確認します。
    func testReturnsMatchingAdapterWhenLinkIsConnectedOrConnecting() {
        let uuid = BLEAdapterLinkTestHarness.targetIdentifier
        let preference = DefaultAdapterPreference(
            adapterID: "bluetooth-low-energy:\(uuid.uuidString)",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "OBDLink CX",
            systemIdentifier: uuid.uuidString
        )

        for linkState in [AdapterLinkState.ready, .discovering, .connecting] {
            let stateProvider = BLEAdapterLinkResidentDiscoveryState(
                linkState: { linkState },
                activePreference: { preference }
            )
            let adapter = stateProvider.connectedBluetoothAdapter()
            XCTAssertNotNil(adapter, "\(linkState)")
            XCTAssertTrue(adapter?.isConnected == true, "\(linkState)")
            XCTAssertEqual(adapter?.connectionState, linkState == .connecting ? .connecting : .connected)
            XCTAssertTrue(adapter.map(preference.matches) == true, "\(linkState)")
        }
    }

    /// Bluetooth Classic でも `.ready` / `.discovering` / `.connecting` で `DefaultAdapterPreference.matches` 一致候補を返すことを検証します。
    ///
    /// 責務: Classic 設定時の接続候補生成・空 `adapterID` 時の接頭辞付与・`RoutingAdapterLink` 初期化子経由の参照を確認します。
    func testReturnsMatchingClassicAdapterAndSupportsRoutingLinkInitializer() {
        let classicPreference = DefaultAdapterPreference(
            adapterID: "bluetooth-classic:external-accessory:42",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42"
        )
        for linkState in [AdapterLinkState.ready, .discovering, .connecting] {
            let provider = BLEAdapterLinkResidentDiscoveryState(
                linkState: { linkState },
                activePreference: { classicPreference }
            )
            let adapter = provider.connectedBluetoothAdapter()
            XCTAssertEqual(adapter?.id, "bluetooth-classic:external-accessory:42", "\(linkState)")
            XCTAssertEqual(adapter?.connectionTransport, .bluetoothClassic, "\(linkState)")
            XCTAssertEqual(adapter?.connectionState, linkState == .connecting ? .connecting : .connected)
            XCTAssertTrue(adapter.map(classicPreference.matches) == true, "\(linkState)")
        }

        let emptyClassicPreference = DefaultAdapterPreference(
            adapterID: "",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42"
        )
        XCTAssertEqual(
            BLEAdapterLinkResidentDiscoveryState(linkState: { .ready }, activePreference: { emptyClassicPreference })
                .connectedBluetoothAdapter()?.id,
            "bluetooth-classic:external-accessory:42"
        )

        let uuid = BLEAdapterLinkTestHarness.targetIdentifier
        let emptyBLEPreference = DefaultAdapterPreference(
            adapterID: "",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "OBDLink CX",
            systemIdentifier: uuid.uuidString
        )
        XCTAssertEqual(
            BLEAdapterLinkResidentDiscoveryState(linkState: { .ready }, activePreference: { emptyBLEPreference })
                .connectedBluetoothAdapter()?.id,
            "bluetooth-low-energy:\(uuid.uuidString)"
        )

        let bleRouterSpy = RoutingSpyAdapterLink(label: "ble")
        let classicRouterSpy = RoutingSpyAdapterLink(label: "classic")
        classicRouterSpy.stateOnStart = .ready
        let router = RoutingAdapterLink(
            bleLink: bleRouterSpy,
            classicLink: classicRouterSpy,
            bleTargetSystemIdentifier: { nil },
            classicTargetSystemIdentifier: { classicPreference.systemIdentifier }
        )
        router.start(preference: classicPreference)
        let routerProvider = BLEAdapterLinkResidentDiscoveryState(link: router)
        XCTAssertEqual(routerProvider.connectedBluetoothAdapter()?.connectionState, .connected)

        let bleHarness = BLEAdapterLinkTestHarness()
        defer { bleHarness.tearDown() }
        bleHarness.driveToReady()
        let bleLinkProvider = BLEAdapterLinkResidentDiscoveryState(link: bleHarness.link)
        XCTAssertEqual(bleLinkProvider.connectedBluetoothAdapter()?.connectionTransport, .bluetoothLowEnergy)
        XCTAssertEqual(bleLinkProvider.connectedBluetoothAdapter()?.connectionState, .connected)
    }

    /// 切断中・待機中・デモ設定・USB設定・不正識別子では候補を返さないことを検証します。
    ///
    /// 責務: 未接続状態やデモ設定・不正識別子が接続中候補として探索結果へ混入しないことを確認します。
    func testReturnsNilWhenInactiveDisconnectedOrDemo() {
        let uuid = BLEAdapterLinkTestHarness.targetIdentifier
        let blePreference = DefaultAdapterPreference(
            adapterID: "bluetooth-low-energy:\(uuid.uuidString)",
            transportMode: .bluetooth,
            displayName: "OBDLink CX",
            systemIdentifier: uuid.uuidString
        )
        let classicPreference = DefaultAdapterPreference(
            adapterID: "bluetooth-classic:42",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42"
        )

        let nonConnectedStates: [AdapterLinkState] = [
            .idle,
            .awaitingPeripheral,
            .disconnected(.peripheralDisconnected(errorDescription: nil)),
            .disconnected(.retryLimitExceeded)
        ]
        for state in nonConnectedStates {
            XCTAssertNil(
                BLEAdapterLinkResidentDiscoveryState(linkState: { state }, activePreference: { blePreference }).connectedBluetoothAdapter(),
                "ble \(state)"
            )
            XCTAssertNil(
                BLEAdapterLinkResidentDiscoveryState(linkState: { state }, activePreference: { classicPreference }).connectedBluetoothAdapter(),
                "classic \(state)"
            )
        }

        let invalidPreferences = [
            DefaultAdapterPreference(adapter: DemoOBDAdapter.bluetoothCandidate),
            DefaultAdapterPreference(
                adapterID: "usb",
                transportMode: .usb,
                connectionTransport: .serial,
                displayName: "USB",
                systemIdentifier: "/dev/cu.usbserial"
            ),
            DefaultAdapterPreference(
                adapterID: "",
                transportMode: .bluetooth,
                connectionTransport: .bluetoothClassic,
                displayName: "Blank Classic",
                systemIdentifier: "   "
            ),
            DefaultAdapterPreference(
                adapterID: "",
                transportMode: .bluetooth,
                connectionTransport: .bluetoothLowEnergy,
                displayName: "Bad BLE",
                systemIdentifier: "not-a-uuid"
            )
        ]
        for preference in invalidPreferences {
            let provider = BLEAdapterLinkResidentDiscoveryState(linkState: { .ready }, activePreference: { preference })
            XCTAssertNil(provider.connectedBluetoothAdapter(), preference.displayName)
        }
    }
}
