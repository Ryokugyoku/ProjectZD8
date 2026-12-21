import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `HomeConnectionStatus` の状態裏付け・常駐リンク監視連携・ツールバー操作の判定規則を検証します。
@MainActor
final class HomeConnectionStatusTests: XCTestCase {
    private typealias Fixture = HomeScreenTestFixture
    private typealias SupervisionFixture = AdapterLinkSupervisionFixtures

    /// 継続受信中のフェーズ `.loaded` のみ真の接続済みとなり、確認済みフラグと接続済みトーンを返します。
    ///
    /// 責務: `telemetry.isReceiving == true` の時だけ `.connected` と `isVerifiedConnected == true` になることを確かめます。
    func testLoadedTelemetryProducesVerifiedConnectedStatus() {
        let status = HomeConnectionStatus(
            telemetry: Fixture.telemetry(phase: .loaded),
            defaultAdapterAvailability: .detected(displayName: "My OBD", endpoint: Fixture.endpoint),
            connectionEndpoint: Fixture.endpoint,
            supervisionState: .standby
        )

        XCTAssertEqual(status.kind, .connected)
        XCTAssertEqual(status.statusKey, "home.connection_status.connected")
        XCTAssertEqual(status.symbolName, "checkmark.circle.fill")
        XCTAssertEqual(status.tone, .connected)
        XCTAssertTrue(status.isVerifiedConnected)
        XCTAssertTrue(status.isConnectionActive)
        XCTAssertFalse(status.isDisconnecting)
        XCTAssertEqual(status.adapterName, "My OBD")
        XCTAssertEqual(status.toolbarAction, .disconnect(isEnabled: true))
    }

    /// 読取開始中 `.reading` は接続中として扱い、接続済みと誤表示しないことを検証します。
    ///
    /// 責務: `.reading` で `isVerifiedConnected == false`、`.connecting`、有効な切断操作となることを確かめます。
    func testReadingTelemetryProducesConnectingStatusWithoutVerifiedConnected() {
        let status = HomeConnectionStatus(
            telemetry: Fixture.telemetry(phase: .reading),
            defaultAdapterAvailability: .notConfigured,
            connectionEndpoint: nil
        )

        XCTAssertEqual(status.kind, .connecting)
        XCTAssertEqual(status.statusKey, "home.connection_status.connecting")
        XCTAssertEqual(status.symbolName, "dot.radiowaves.left.and.right")
        XCTAssertEqual(status.tone, .accent)
        XCTAssertFalse(status.isVerifiedConnected)
        XCTAssertTrue(status.isConnectionActive)
        XCTAssertFalse(status.isDisconnecting)
        XCTAssertNil(status.adapterName)
        XCTAssertEqual(status.toolbarAction, .disconnect(isEnabled: true))
    }

    /// 一時停止中 `.paused` は回復試行中か猶予待機中かを区別して返し、接続済みと偽らないことを検証します。
    ///
    /// 責務: `pauseStatus?.isRecovering` の有無・真偽による `.recovering` と `.paused` の分岐を確かめます。
    func testPausedTelemetryDistinguishesRecoveringAndPaused() {
        var recoveringTelemetry = Fixture.telemetry(phase: .paused)
        recoveringTelemetry.pauseStatus = LiveTelemetryPauseStatus(
            .recovering(cause: .linkLost, stage: .reconnectLink, attempt: 1)
        )
        let recovering = HomeConnectionStatus(
            telemetry: recoveringTelemetry,
            defaultAdapterAvailability: .notDetected(displayName: "Adapter"),
            connectionEndpoint: nil
        )

        XCTAssertEqual(recovering.kind, .recovering)
        XCTAssertEqual(recovering.statusKey, "home.connection_status.recovering")
        XCTAssertEqual(recovering.symbolName, "arrow.clockwise.circle.fill")
        XCTAssertEqual(recovering.tone, .warning)
        XCTAssertFalse(recovering.isVerifiedConnected)
        XCTAssertTrue(recovering.isConnectionActive)
        XCTAssertEqual(recovering.toolbarAction, .disconnect(isEnabled: true))

        var stalledTelemetry = Fixture.telemetry(phase: .paused)
        stalledTelemetry.pauseStatus = LiveTelemetryPauseStatus(.paused(cause: .responseStall))
        let paused = HomeConnectionStatus(
            telemetry: stalledTelemetry,
            defaultAdapterAvailability: .notDetected(displayName: "Adapter"),
            connectionEndpoint: nil
        )
        let nilPauseStatus = HomeConnectionStatus(
            telemetry: Fixture.telemetry(phase: .paused),
            defaultAdapterAvailability: .notConfigured,
            connectionEndpoint: nil
        )

        for status in [paused, nilPauseStatus] {
            XCTAssertEqual(status.kind, .paused)
            XCTAssertEqual(status.statusKey, "home.connection_status.paused")
            XCTAssertEqual(status.symbolName, "pause.circle.fill")
            XCTAssertEqual(status.tone, .warning)
            XCTAssertFalse(status.isVerifiedConnected)
            XCTAssertTrue(status.isConnectionActive)
            XCTAssertEqual(status.toolbarAction, .disconnect(isEnabled: true))
        }
    }

    /// 終了中 `.stopping` は切断中表示になり、切断操作を無効化することを検証します。
    ///
    /// 責務: `.stopping` で `isDisconnecting == true` および `.disconnect(isEnabled: false)` となることを確かめます。
    func testStoppingTelemetryProducesDisconnectingStatusAndDisabledDisconnect() {
        let status = HomeConnectionStatus(
            telemetry: Fixture.telemetry(phase: .stopping),
            defaultAdapterAvailability: .detected(displayName: "My OBD", endpoint: Fixture.endpoint),
            connectionEndpoint: Fixture.endpoint
        )

        XCTAssertEqual(status.kind, .disconnecting)
        XCTAssertEqual(status.statusKey, "home.connection_status.disconnecting")
        XCTAssertEqual(status.symbolName, "stop.circle.fill")
        XCTAssertEqual(status.tone, .warning)
        XCTAssertFalse(status.isVerifiedConnected)
        XCTAssertTrue(status.isConnectionActive)
        XCTAssertTrue(status.isDisconnecting)
        XCTAssertEqual(status.toolbarAction, .disconnect(isEnabled: false))
    }

    /// 非接続フェーズ `.idle` / `.failed` では常駐監視状態と既定アダプター可否に基づく待機表現と操作を返します。
    ///
    /// 責務: `.idle` と `.failed` 双方で `isConnectionActive == false`、`.standby` 時に `availability` が使われることを確かめます。
    func testIdleAndFailedTelemetryFallbackToAvailabilityWhenStandbyOrNil() {
        let availabilities: [(
            DefaultAdapterAvailability,
            OBDConnectionEndpoint?,
            HomeConnectionStatus.Kind,
            String,
            String,
            HomeConnectionStatus.ToolbarAction
        )] = [
            (
                .detected(displayName: "Detected OBD", endpoint: Fixture.endpoint),
                Fixture.otherEndpoint,
                .readyToConnect,
                "home.adapter.detected",
                "checkmark.circle.fill",
                .connect(Fixture.otherEndpoint)
            ),
            (
                .detected(displayName: "Detected OBD", endpoint: Fixture.endpoint),
                nil,
                .readyToConnect,
                "home.adapter.detected",
                "checkmark.circle.fill",
                .connect(nil)
            ),
            (
                .notDetected(displayName: "Missing OBD"),
                Fixture.endpoint,
                .adapterNotDetected,
                "home.adapter.not_detected",
                "exclamationmark.circle.fill",
                .setupAdapter
            ),
            (
                .notConfigured,
                nil,
                .adapterNotConfigured,
                "home.adapter.setup_required",
                "exclamationmark.circle.fill",
                .setupAdapter
            )
        ]

        for phase in [LiveTelemetryState.Phase.idle, .failed] {
            for (availability, endpoint, expectedKind, expectedKey, expectedSymbol, expectedAction) in availabilities {
                assertStandbyFallback(
                    phase: phase,
                    availability: availability,
                    endpoint: endpoint,
                    expectedKind: expectedKind,
                    expectedKey: expectedKey,
                    expectedSymbol: expectedSymbol,
                    expectedAction: expectedAction
                )
            }
        }
    }

    /// `.standby` と `nil` 双方で既定アダプター可否に基づくフォールバック表示が一致することを検証します。
    ///
    /// 責務: 2通りの未接続常駐監視状態に対して `HomeConnectionStatus` の各項目を照合します。
    private func assertStandbyFallback(
        phase: LiveTelemetryState.Phase,
        availability: DefaultAdapterAvailability,
        endpoint: OBDConnectionEndpoint?,
        expectedKind: HomeConnectionStatus.Kind,
        expectedKey: String,
        expectedSymbol: String,
        expectedAction: HomeConnectionStatus.ToolbarAction
    ) {
        for supervision: AdapterLinkSupervisionState? in [nil, .standby] {
            let status = HomeConnectionStatus(
                telemetry: Fixture.telemetry(phase: phase),
                defaultAdapterAvailability: availability,
                connectionEndpoint: endpoint,
                supervisionState: supervision
            )

            XCTAssertEqual(status.kind, expectedKind, "\(phase) \(availability)")
            XCTAssertEqual(status.statusKey, expectedKey, "\(phase) \(availability)")
            XCTAssertEqual(status.symbolName, expectedSymbol, "\(phase) \(availability)")
            XCTAssertEqual(status.tone, .neutral, "\(phase) \(availability)")
            XCTAssertFalse(status.isVerifiedConnected)
            XCTAssertFalse(status.isConnectionActive)
            XCTAssertFalse(status.isDisconnecting)
            XCTAssertEqual(status.adapterName, availability.displayName)
            XCTAssertEqual(status.toolbarAction, expectedAction)
        }
    }

    /// 常駐リンク監視の初期化・車両確認中・確認休止・車両検知の各段階に対応するステータスと色調を返します。
    ///
    /// 責務: `AdapterLinkSupervisionState` の前段階全ケースで `isVerifiedConnected == false` と正しい表示表現を確かめます。
    func testSupervisionPreRecordingStatesMapToExpectedPresentations() {
        let cases: [(AdapterLinkSupervisionState, HomeConnectionStatus.Kind, String, String, HomeConnectionStatus.Tone)] = [
            (
                .initializing(linkReadyAt: SupervisionFixture.referenceDate),
                .initializing,
                "home.connection_status.initializing",
                "antenna.radiowaves.left.and.right",
                .accent
            ),
            (
                .confirmingVehicle(SupervisionFixture.confirmation(phase: .probing)),
                .confirmingVehicle,
                "home.connection_status.confirming_vehicle",
                "magnifyingglass",
                .accent
            ),
            (
                .confirmingVehicle(SupervisionFixture.confirmation(phase: .paused)),
                .confirmationPaused,
                "home.connection_status.confirmation_paused",
                "pause.circle.fill",
                .warning
            ),
            (
                .vehicleDetected(SupervisionFixture.detectedVehicle, phase: .readingVIN),
                .readingVIN,
                "home.connection_status.reading_vin",
                "car.side.fill",
                .accent
            ),
            (
                .vehicleDetected(SupervisionFixture.detectedVehicle, phase: .awaitingRecordingStart),
                .awaitingRecordingStart,
                "home.connection_status.awaiting_recording_start",
                "car.side.fill",
                .accent
            )
        ]

        for (supervisionState, expectedKind, expectedKey, expectedSymbol, expectedTone) in cases {
            let status = HomeConnectionStatus(
                telemetry: Fixture.telemetry(phase: .idle),
                defaultAdapterAvailability: .detected(displayName: "BLE OBD", endpoint: Fixture.endpoint),
                connectionEndpoint: Fixture.endpoint,
                supervisionState: supervisionState
            )

            XCTAssertEqual(status.kind, expectedKind, "\(supervisionState)")
            XCTAssertEqual(status.statusKey, expectedKey, "\(supervisionState)")
            XCTAssertEqual(status.symbolName, expectedSymbol, "\(supervisionState)")
            XCTAssertEqual(status.tone, expectedTone, "\(supervisionState)")
            XCTAssertFalse(status.isVerifiedConnected, "\(supervisionState)")
            XCTAssertFalse(status.isConnectionActive, "\(supervisionState)")
            XCTAssertFalse(status.isDisconnecting, "\(supervisionState)")
            XCTAssertEqual(status.toolbarAction, .connect(Fixture.endpoint), "\(supervisionState)")
        }
    }

    /// 常駐監視の `.recording` / `.finishing` / `.heldAfterUserStop` はテレメトリ受信裏付け無しでは接続済みになりません。
    ///
    /// 責務: `.recording` でも `isVerifiedConnected == false` であり、`.finishing`・`.heldAfterUserStop` 全段階および `.failed` 時も正確に射影されることを確かめます。
    func testSupervisionRecordingFinishingAndHeldStatesNeverFakeVerifiedConnected() {
        let heldSubPhases: [AdapterLinkHeldWatch] = [
            .awaitingStart,
            .awaitingLink(userStoppedAt: SupervisionFixture.referenceDate),
            AdapterLinkHeldWatch(consecutiveNoResponses: 1, phase: .watching(endsAt: SupervisionFixture.date(300))),
            AdapterLinkHeldWatch(consecutiveNoResponses: 2, phase: .stopped)
        ]
        var cases: [(AdapterLinkSupervisionState, HomeConnectionStatus.Kind, String, String, HomeConnectionStatus.Tone)] = [
            (
                .recording(SupervisionFixture.detectedVehicle),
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
            )
        ]
        for heldWatch in heldSubPhases {
            cases.append((
                .heldAfterUserStop(heldWatch),
                .heldAfterUserStop,
                "home.connection_status.held_after_user_stop",
                "hand.raised.fill",
                .warning
            ))
        }

        for (supervisionState, expectedKind, expectedKey, expectedSymbol, expectedTone) in cases {
            assertNonActiveSupervisionStatus(
                supervisionState,
                expectedKind: expectedKind,
                expectedKey: expectedKey,
                expectedSymbol: expectedSymbol,
                expectedTone: expectedTone
            )
        }
    }

    /// 非接続フェーズ（`.idle`・`.failed`）での常駐監視ステータスとツールバー操作を照合します。
    ///
    /// 責務: `.idle` と `.failed` 双方で期待種別・文言・記号・色調・未確認フラグ・操作が一致することを確かめます。
    private func assertNonActiveSupervisionStatus(
        _ supervisionState: AdapterLinkSupervisionState,
        expectedKind: HomeConnectionStatus.Kind,
        expectedKey: String,
        expectedSymbol: String,
        expectedTone: HomeConnectionStatus.Tone
    ) {
        for phase in [LiveTelemetryState.Phase.idle, .failed] {
            let status = HomeConnectionStatus(
                telemetry: Fixture.telemetry(phase: phase),
                defaultAdapterAvailability: .notDetected(displayName: "BLE OBD"),
                connectionEndpoint: nil,
                supervisionState: supervisionState
            )

            XCTAssertEqual(status.kind, expectedKind, "\(phase) \(supervisionState)")
            XCTAssertEqual(status.statusKey, expectedKey, "\(phase) \(supervisionState)")
            XCTAssertEqual(status.symbolName, expectedSymbol, "\(phase) \(supervisionState)")
            XCTAssertEqual(status.tone, expectedTone, "\(phase) \(supervisionState)")
            XCTAssertFalse(status.isVerifiedConnected, "\(phase) \(supervisionState)")
            XCTAssertFalse(status.isDisconnecting, "\(phase) \(supervisionState)")
            XCTAssertEqual(status.toolbarAction, .setupAdapter, "\(phase) \(supervisionState)")
        }
    }

    /// 手動接続などで `telemetry.isConnectionActive == true` の時は常駐監視状態よりテレメトリ状態が優先されます。
    ///
    /// 責務: `.heldAfterUserStop` や `.confirmingVehicle` であっても `.loaded` / `.reading` が優先されることを確かめます。
    func testActiveTelemetryTakesPriorityOverSupervisionState() {
        let heldWhileLoaded = HomeConnectionStatus(
            telemetry: Fixture.telemetry(phase: .loaded),
            defaultAdapterAvailability: .notConfigured,
            connectionEndpoint: nil,
            supervisionState: .heldAfterUserStop(.awaitingStart)
        )
        XCTAssertEqual(heldWhileLoaded.kind, .connected)
        XCTAssertEqual(heldWhileLoaded.tone, .connected)
        XCTAssertTrue(heldWhileLoaded.isVerifiedConnected)

        let heldWhileReading = HomeConnectionStatus(
            telemetry: Fixture.telemetry(phase: .reading),
            defaultAdapterAvailability: .notConfigured,
            connectionEndpoint: nil,
            supervisionState: .confirmingVehicle(SupervisionFixture.confirmation(phase: .probing))
        )
        XCTAssertEqual(heldWhileReading.kind, .connecting)
        XCTAssertEqual(heldWhileReading.tone, .accent)
        XCTAssertFalse(heldWhileReading.isVerifiedConnected)
    }
}
