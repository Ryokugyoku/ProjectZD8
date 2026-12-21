import XCTest
import ZD8Domain
@testable import ProjectZD8

/// 既定アダプターの状態からアダプターカードの名前・文言キー・記号・主操作を決める規則を検証します。
@MainActor
final class HomeAdapterCardContentTests: XCTestCase {
    private typealias Fixture = HomeScreenTestFixture

    /// 未設定時の見出しキーは未設定の文言です。
    ///
    /// 責務: `notConfiguredTitleKey` を確かめます。
    func testNotConfiguredTitleKey() {
        XCTAssertEqual(HomeAdapterCardContent.notConfiguredTitleKey, "home.adapter.not_configured")
    }

    /// 検出済みは名前・検出済みの文言・チェックとケーブルの記号を持ち、接続先へつなぐ操作になります。
    ///
    /// 責務: detected の全プロパティを確かめます。
    func testDetected() {
        let content = HomeAdapterCardContent(
            availability: .detected(displayName: "My Adapter", endpoint: Fixture.endpoint),
            connectionEndpoint: Fixture.endpoint
        )

        XCTAssertEqual(content.adapterName, "My Adapter")
        XCTAssertEqual(content.statusKey, "home.adapter.detected")
        XCTAssertEqual(content.statusSymbol, "checkmark.circle.fill")
        XCTAssertEqual(content.statusTone, .neutral)
        XCTAssertEqual(content.connectionKind, .readyToConnect)
        XCTAssertEqual(content.adapterSymbol, "cable.connector.horizontal")
        XCTAssertTrue(content.isDetected)
        XCTAssertEqual(content.primaryAction, .connect(Fixture.endpoint))
    }

    /// 検出済みの主操作は、検出された接続先ではなく渡された接続先を使います。
    ///
    /// 責務: OS ごとの規則で選ばれた接続先がそのまま操作に入ることを確かめます。
    func testDetectedUsesGivenConnectionEndpoint() {
        let content = HomeAdapterCardContent(
            availability: .detected(displayName: "My Adapter", endpoint: Fixture.endpoint),
            connectionEndpoint: Fixture.otherEndpoint
        )

        XCTAssertEqual(content.primaryAction, .connect(Fixture.otherEndpoint))
    }

    /// 検出済みでも接続先が無ければ、接続先なしの接続操作(無効表示)になります。
    ///
    /// 責務: detected で endpoint が nil の時の主操作を確かめます。
    func testDetectedWithoutEndpointConnectsToNil() {
        let content = HomeAdapterCardContent(
            availability: .detected(displayName: "My Adapter", endpoint: Fixture.endpoint),
            connectionEndpoint: nil
        )

        XCTAssertEqual(content.primaryAction, .connect(nil))
        XCTAssertNotEqual(content.primaryAction, .setupAdapter)
    }

    /// 未検出は名前・未検出の文言・警告とケーブル切断の記号を持ち、アダプター設定の操作になります。
    ///
    /// 責務: notDetected の全プロパティを、接続先が渡されても設定操作になることを含めて確かめます。
    func testNotDetected() {
        let content = HomeAdapterCardContent(
            availability: .notDetected(displayName: "My Adapter"),
            connectionEndpoint: Fixture.endpoint
        )

        XCTAssertEqual(content.adapterName, "My Adapter")
        XCTAssertEqual(content.statusKey, "home.adapter.not_detected")
        XCTAssertEqual(content.statusSymbol, "exclamationmark.circle.fill")
        XCTAssertEqual(content.statusTone, .neutral)
        XCTAssertEqual(content.connectionKind, .adapterNotDetected)
        XCTAssertEqual(content.adapterSymbol, "cable.connector.slash")
        XCTAssertFalse(content.isDetected)
        XCTAssertEqual(content.primaryAction, .setupAdapter)
    }

    /// 未設定は名前が無く、設定が必要な文言・警告とケーブル切断の記号で、アダプター設定の操作になります。
    ///
    /// 責務: notConfigured の全プロパティを確かめます。
    func testNotConfigured() {
        let content = HomeAdapterCardContent(availability: .notConfigured, connectionEndpoint: nil)

        XCTAssertNil(content.adapterName)
        XCTAssertEqual(content.statusKey, "home.adapter.setup_required")
        XCTAssertEqual(content.statusSymbol, "exclamationmark.circle.fill")
        XCTAssertEqual(content.statusTone, .neutral)
        XCTAssertEqual(content.connectionKind, .adapterNotConfigured)
        XCTAssertEqual(content.adapterSymbol, "cable.connector.slash")
        XCTAssertFalse(content.isDetected)
        XCTAssertEqual(content.primaryAction, .setupAdapter)
    }

    /// 常駐リンク監視の待機状態 `.standby` では、既定アダプター可否に基づく通常カード表示にフォールバックします。
    ///
    /// 責務: `supervisionState: .standby` が `nil` と同じ表示内容になることを確かめます。
    func testStandbySupervisionFallsBackToAvailability() {
        let availability = DefaultAdapterAvailability.detected(displayName: "My Adapter", endpoint: Fixture.endpoint)
        let withNil = HomeAdapterCardContent(availability: availability, connectionEndpoint: Fixture.endpoint, supervisionState: nil)
        let withStandby = HomeAdapterCardContent(availability: availability, connectionEndpoint: Fixture.endpoint, supervisionState: .standby)

        XCTAssertEqual(withStandby, withNil)
    }

    /// 常駐リンク監視が進行中または停止保持中の時は、その段階に応じた文言キー・記号・色調・種別を表示します。
    ///
    /// 責務: `AdapterLinkSupervisionState` 全非待機ケースがカード表示へ反映され、主操作と検出可否は維持されることを確かめます。
    func testSupervisionStatesUpdateStatusWhilePreservingAdapterAction() {
        let supervisionFixture = AdapterLinkSupervisionFixtures.self
        let cases: [(AdapterLinkSupervisionState, HomeConnectionStatus.Kind, String, String, HomeConnectionStatus.Tone)] = [
            (
                .initializing(linkReadyAt: supervisionFixture.referenceDate),
                .initializing,
                "home.connection_status.initializing",
                "antenna.radiowaves.left.and.right",
                .accent
            ),
            (
                .confirmingVehicle(supervisionFixture.confirmation(phase: .probing)),
                .confirmingVehicle,
                "home.connection_status.confirming_vehicle",
                "magnifyingglass",
                .accent
            ),
            (
                .confirmingVehicle(supervisionFixture.confirmation(phase: .paused)),
                .confirmationPaused,
                "home.connection_status.confirmation_paused",
                "pause.circle.fill",
                .warning
            ),
            (
                .vehicleDetected(supervisionFixture.detectedVehicle, phase: .readingVIN),
                .readingVIN,
                "home.connection_status.reading_vin",
                "car.side.fill",
                .accent
            ),
            (
                .vehicleDetected(supervisionFixture.detectedVehicle, phase: .awaitingRecordingStart),
                .awaitingRecordingStart,
                "home.connection_status.awaiting_recording_start",
                "car.side.fill",
                .accent
            ),
            (
                .recording(supervisionFixture.detectedVehicle),
                .connecting,
                "home.connection_status.connecting",
                "dot.radiowaves.left.and.right",
                .accent
            ),
            (
                .finishing,
                .disconnecting,
                "home.connection_status.disconnecting",
                "stop.circle.fill",
                .warning
            ),
            (
                .heldAfterUserStop(.awaitingStart),
                .heldAfterUserStop,
                "home.connection_status.held_after_user_stop",
                "hand.raised.fill",
                .warning
            )
        ]

        for (supervisionState, expectedKind, expectedKey, expectedSymbol, expectedTone) in cases {
            let content = HomeAdapterCardContent(
                availability: .detected(displayName: "BLE Adapter", endpoint: Fixture.endpoint),
                connectionEndpoint: Fixture.endpoint,
                supervisionState: supervisionState
            )

            XCTAssertEqual(content.connectionKind, expectedKind, "\(supervisionState)")
            XCTAssertEqual(content.statusKey, expectedKey, "\(supervisionState)")
            XCTAssertEqual(content.statusSymbol, expectedSymbol, "\(supervisionState)")
            XCTAssertEqual(content.statusTone, expectedTone, "\(supervisionState)")
            XCTAssertEqual(content.adapterName, "BLE Adapter", "\(supervisionState)")
            XCTAssertEqual(content.adapterSymbol, "cable.connector.horizontal", "\(supervisionState)")
            XCTAssertTrue(content.isDetected, "\(supervisionState)")
            XCTAssertEqual(content.primaryAction, .connect(Fixture.endpoint), "\(supervisionState)")
        }
    }

    /// 接続方式バッジ・注記非表示・重複排除付き常駐 Bluetooth（BLE/Classic）リンク詳細表示が正しく解決されることを検証します。
    ///
    /// 責務: `transportBadgeKey` / `transportNoticeKey`（常に `nil`） / `linkDetailKey` / `linkDetailTone` の全分岐を確かめます。
    func testTransportBadgeNoticeAndLinkDetailPresentation() {
        let classic = HomeAdapterCardContent(
            availability: .notDetected(displayName: "OBDLink MX+"),
            connectionEndpoint: nil,
            supervisionState: .standby,
            connectionTransport: .bluetoothClassic,
            linkState: .awaitingPeripheral
        )
        XCTAssertEqual(classic.transportBadgeKey, "device_connection.transport.bluetooth_classic")
        XCTAssertNil(classic.transportNoticeKey)
        XCTAssertEqual(classic.statusKey, "home.connection_status.awaiting_peripheral")
        XCTAssertNil(classic.linkDetailKey)
        XCTAssertEqual(classic.linkDetailTone, .neutral)

        let classicDistinctDetail = HomeAdapterCardContent(
            availability: .detected(displayName: "OBDLink MX+", endpoint: Fixture.endpoint),
            connectionEndpoint: Fixture.endpoint,
            supervisionState: .standby,
            connectionTransport: .bluetoothClassic,
            linkState: .disconnected(.peripheralDisconnected(errorDescription: nil))
        )
        XCTAssertEqual(classicDistinctDetail.transportBadgeKey, "device_connection.transport.bluetooth_classic")
        XCTAssertNil(classicDistinctDetail.transportNoticeKey)
        XCTAssertEqual(classicDistinctDetail.statusKey, "home.adapter.detected")
        XCTAssertEqual(classicDistinctDetail.linkDetailKey, "home.connection_status.disconnected.peripheral_disconnected")
        XCTAssertEqual(classicDistinctDetail.linkDetailTone, .warning)

        let bleDuplicateStatus = HomeAdapterCardContent(
            availability: .notDetected(displayName: "OBDLink CX"),
            connectionEndpoint: nil,
            supervisionState: .standby,
            connectionTransport: .bluetoothLowEnergy,
            linkState: .awaitingPeripheral
        )
        XCTAssertEqual(bleDuplicateStatus.transportBadgeKey, "device_connection.transport.ble")
        XCTAssertNil(bleDuplicateStatus.transportNoticeKey)
        XCTAssertEqual(bleDuplicateStatus.statusKey, "home.connection_status.awaiting_peripheral")
        XCTAssertNil(bleDuplicateStatus.linkDetailKey)

        let bleDistinctDetail = HomeAdapterCardContent(
            availability: .detected(displayName: "OBDLink CX", endpoint: Fixture.endpoint),
            connectionEndpoint: Fixture.endpoint,
            supervisionState: .standby,
            connectionTransport: .bluetoothLowEnergy,
            linkState: .disconnected(.peripheralDisconnected(errorDescription: nil))
        )
        XCTAssertEqual(bleDistinctDetail.statusKey, "home.adapter.detected")
        XCTAssertEqual(bleDistinctDetail.linkDetailKey, "home.connection_status.disconnected.peripheral_disconnected")
        XCTAssertEqual(bleDistinctDetail.linkDetailTone, .warning)

        let notConfigured = HomeAdapterCardContent(
            availability: .notConfigured,
            connectionEndpoint: nil,
            supervisionState: .standby,
            connectionTransport: .bluetoothClassic,
            linkState: .connecting
        )
        XCTAssertNil(notConfigured.transportBadgeKey)
        XCTAssertNil(notConfigured.transportNoticeKey)
        XCTAssertNil(notConfigured.linkDetailKey)
    }
}
