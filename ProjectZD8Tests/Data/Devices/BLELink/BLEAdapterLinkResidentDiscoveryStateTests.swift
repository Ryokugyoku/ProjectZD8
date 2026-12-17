import Foundation
import XCTest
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

    /// 切断中・待機中・デモ設定・USB設定では候補を返さないことを検証します。
    ///
    /// 責務: 未接続状態やデモ設定がBLE接続中候補として探索結果へ混入しないことを確認します。
    func testReturnsNilWhenInactiveDisconnectedOrDemo() {
        let uuid = BLEAdapterLinkTestHarness.targetIdentifier
        let blePreference = DefaultAdapterPreference(
            adapterID: "bluetooth-low-energy:\(uuid.uuidString)",
            transportMode: .bluetooth,
            displayName: "OBDLink CX",
            systemIdentifier: uuid.uuidString
        )

        let nonConnectedStates: [AdapterLinkState] = [
            .idle,
            .awaitingPeripheral,
            .disconnected(.peripheralDisconnected(errorDescription: nil)),
            .disconnected(.retryLimitExceeded)
        ]
        for state in nonConnectedStates {
            let provider = BLEAdapterLinkResidentDiscoveryState(
                linkState: { state },
                activePreference: { blePreference }
            )
            XCTAssertNil(provider.connectedBluetoothAdapter(), "\(state)")
        }

        let demoPreference = DefaultAdapterPreference(adapter: DemoOBDAdapter.bluetoothCandidate)
        let demoProvider = BLEAdapterLinkResidentDiscoveryState(
            linkState: { .ready },
            activePreference: { demoPreference }
        )
        XCTAssertNil(demoProvider.connectedBluetoothAdapter())
    }
}
