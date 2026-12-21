import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 表示状態のフェーズからホームの配置を選び、アダプターカードとセッション見出しを組み立てる規則を検証します。
@MainActor
final class HomeScreenStateTests: XCTestCase {
    private typealias Fixture = HomeScreenTestFixture

    private let allPhases: [LiveTelemetryState.Phase] = [.idle, .reading, .loaded, .paused, .stopping, .failed]
    private let connectedPhases: Set<LiveTelemetryState.Phase> = [.reading, .loaded, .paused, .stopping]
    private let vehicleID = VehicleID()

    /// 指定フェーズのホーム状態を作ります。
    ///
    /// 責務: 検出済みアダプター・進行中セッション・名前付き車両を揃えた状態を返します。
    private func screen(
        phase: LiveTelemetryState.Phase,
        supervisionState: AdapterLinkSupervisionState? = nil
    ) -> HomeScreenState {
        HomeScreenState(
            defaultAdapterAvailability: .detected(displayName: "My Adapter", endpoint: Fixture.endpoint),
            connectionEndpoint: Fixture.otherEndpoint,
            telemetry: Fixture.telemetry(phase: phase, vehicle: .registered(vehicleID, vehicleModelCode: nil)),
            activeSession: Fixture.session(),
            vehicles: [Fixture.vehicle(id: vehicleID, name: "BRZ")],
            supervisionState: supervisionState
        )
    }

    /// 接続中の4フェーズはセッションの配置、待機と失敗はアダプター設定の配置です。
    ///
    /// 責務: 6フェーズの `layout` を確かめます。
    func testLayoutForEachPhase() {
        for phase in allPhases {
            let expected: HomeScreenLayout = connectedPhases.contains(phase) ? .connectedSession : .adapterSetup

            XCTAssertEqual(screen(phase: phase).layout, expected, "\(phase)")
        }
    }

    /// セッション見出しはセッションの配置の時だけ値を持ち、中身は同じ入力から作った見出しです。
    ///
    /// 責務: 接続中の4フェーズで `sessionHeader` の値を確かめます。
    func testSessionHeaderWhileConnected() throws {
        for phase in connectedPhases {
            let header = try XCTUnwrap(screen(phase: phase).sessionHeader, "\(phase)")

            XCTAssertEqual(header.vehicle, .named("BRZ"), "\(phase)")
            XCTAssertEqual(header.recording, .recording(startedAt: Fixture.startedAt), "\(phase)")
            XCTAssertEqual(header.isDisconnectEnabled, phase != .stopping, "\(phase)")
        }
    }

    /// 待機と失敗ではセッション見出しを持ちません。
    ///
    /// 責務: アダプター設定の配置で `sessionHeader` が nil であることを確かめます。
    func testNoSessionHeaderOutsideConnection() {
        for phase in [LiveTelemetryState.Phase.idle, .failed] {
            XCTAssertNil(screen(phase: phase).sessionHeader, "\(phase)")
        }
    }

    /// アダプターカードは配置に関係なく常に作り、渡された接続先を使います。
    ///
    /// 責務: 6フェーズで `adapterCard` の中身を確かめます。
    func testAdapterCardIsAlwaysBuilt() {
        for phase in allPhases {
            let card = screen(phase: phase).adapterCard

            XCTAssertEqual(card.adapterName, "My Adapter", "\(phase)")
            XCTAssertEqual(card.statusKey, "home.adapter.detected", "\(phase)")
            XCTAssertEqual(card.primaryAction, .connect(Fixture.otherEndpoint), "\(phase)")
        }
    }

    /// 未設定のアダプターでも、カードは設定操作として作ります。
    ///
    /// 責務: availability が notConfigured の時の `adapterCard` を確かめます。
    func testAdapterCardForNotConfigured() {
        let state = HomeScreenState(
            defaultAdapterAvailability: .notConfigured,
            connectionEndpoint: nil,
            telemetry: Fixture.telemetry(phase: .idle),
            activeSession: nil,
            vehicles: []
        )

        XCTAssertNil(state.adapterCard.adapterName)
        XCTAssertEqual(state.adapterCard.primaryAction, .setupAdapter)
        XCTAssertEqual(state.layout, .adapterSetup)
        XCTAssertEqual(state.connectionStatus.kind, .adapterNotConfigured)
    }

    /// 統一接続ステータスは `.loaded` の時だけ確認済み接続となり、接続見出しへ同じ接続ステータスを引き渡します。
    ///
    /// 責務: `connectionStatus` と `sessionHeader?.connectionStatus` の整合、および `.loaded` のみ `isVerifiedConnected == true` となることを確かめます。
    func testConnectionStatusAndSessionHeaderConsistencyAcrossPhases() throws {
        for phase in allPhases {
            let state = screen(phase: phase)

            XCTAssertEqual(state.connectionStatus.isVerifiedConnected, phase == .loaded, "\(phase)")
            XCTAssertEqual(state.connectionStatus.isConnectionActive, connectedPhases.contains(phase), "\(phase)")
            if connectedPhases.contains(phase) {
                let header = try XCTUnwrap(state.sessionHeader, "\(phase)")
                XCTAssertEqual(header.adapterName, "My Adapter", "\(phase)")
                XCTAssertEqual(header.connectionStatus, state.connectionStatus, "\(phase)")
            }
        }
    }

    /// 非接続時の常駐監視状態は `connectionStatus` と `adapterCard` の双方へ一貫して伝播します。
    ///
    /// 責務: `.heldAfterUserStop` などの常駐監視状態が、配置は `.adapterSetup` のまま両表示モデルへ反映されることを確かめます。
    func testSupervisionStatePropagatesToConnectionStatusAndAdapterCard() {
        let held = screen(phase: .idle, supervisionState: .heldAfterUserStop(.awaitingStart))
        XCTAssertEqual(held.layout, .adapterSetup)
        XCTAssertEqual(held.connectionStatus.kind, .heldAfterUserStop)
        XCTAssertEqual(held.connectionStatus.tone, .warning)
        XCTAssertFalse(held.connectionStatus.isVerifiedConnected)
        XCTAssertEqual(held.adapterCard.connectionKind, .heldAfterUserStop)
        XCTAssertEqual(held.adapterCard.statusKey, "home.connection_status.held_after_user_stop")
        XCTAssertEqual(held.adapterCard.statusTone, .warning)

        let confirming = screen(
            phase: .idle,
            supervisionState: .confirmingVehicle(AdapterLinkSupervisionFixtures.confirmation(phase: .probing))
        )
        XCTAssertEqual(confirming.connectionStatus.kind, .confirmingVehicle)
        XCTAssertEqual(confirming.adapterCard.connectionKind, .confirmingVehicle)
        XCTAssertEqual(confirming.adapterCard.statusKey, "home.connection_status.confirming_vehicle")
    }

    /// 接続中フェーズでは常駐監視が停止保持中であっても接続中レイアウトと `connectionStatus` が優先されます。
    ///
    /// 責務: `telemetry.isConnectionActive == true` と `supervisionState == .heldAfterUserStop` 競合時の優先規則を確かめます。
    func testConnectedLayoutOverridesSupervisionHeldState() throws {
        let state = screen(phase: .loaded, supervisionState: .heldAfterUserStop(.awaitingStart))

        XCTAssertEqual(state.layout, .connectedSession)
        XCTAssertEqual(state.connectionStatus.kind, .connected)
        XCTAssertTrue(state.connectionStatus.isVerifiedConnected)
        let header = try XCTUnwrap(state.sessionHeader)
        XCTAssertEqual(header.connectionStatus.kind, .connected)
    }

    /// `defaultAdapterTransport` と `linkState` が `connectionStatus` および `adapterCard` の双方へ伝播することを検証します。
    ///
    /// 責務: 新設の接続方式と常駐リンク状態引数が `HomeScreenState` の統合表示に反映されることを確かめます。
    func testDefaultAdapterTransportAndLinkStatePropagateToStatusAndCard() {
        let state = HomeScreenState(
            defaultAdapterAvailability: .notDetected(displayName: "OBDLink CX"),
            connectionEndpoint: nil,
            telemetry: Fixture.telemetry(phase: .idle),
            activeSession: nil,
            vehicles: [],
            supervisionState: .standby,
            defaultAdapterTransport: .bluetoothLowEnergy,
            linkState: .disconnected(.bluetoothPoweredOff)
        )

        XCTAssertEqual(state.connectionStatus.kind, .adapterNotDetected)
        XCTAssertEqual(state.connectionStatus.statusKey, "home.connection_status.disconnected.bluetooth_powered_off")
        XCTAssertEqual(state.connectionStatus.tone, .warning)
        XCTAssertEqual(state.adapterCard.transportBadgeKey, "device_connection.transport.ble")
        XCTAssertEqual(state.adapterCard.statusKey, "home.connection_status.disconnected.bluetooth_powered_off")
        XCTAssertNil(state.adapterCard.linkDetailKey)
    }
}
