import XCTest
@testable import ProjectZD8
import ZD8Domain

/// Phase 2A Step 2（Demo 除外・`.terminal` 復帰・`0100` 再初期化・手動切断時直接見張り・非 VIN `obdIdentifier` 伝播）を検証します。
@MainActor
final class AdapterLinkSupervisionPhase2ATests: XCTestCase {
    private typealias F = AdapterLinkSupervisionFixtures
    private typealias A = AdapterLinkSupervisionResultAssertions

    private let transition = AdapterLinkSupervisionTransition()
    private var harnesses: [AdapterLinkSupervisionHarness] = []

    override func tearDown() async throws {
        harnesses.forEach { $0.finishAllPending() }
        harnesses.removeAll()
        try await super.tearDown()
    }

    private func makeHarness(
        defaultAdapter: DefaultAdapterPreference? = F.blePreference,
        isAutomaticRecordingEnabled: Bool = false
    ) -> AdapterLinkSupervisionHarness {
        let harness = AdapterLinkSupervisionHarness(
            defaultAdapter: defaultAdapter,
            isAutomaticRecordingEnabled: isAutomaticRecordingEnabled
        )
        harnesses.append(harness)
        return harness
    }

    /// Demo BLE アダプター設定時は監視開始しても常駐リンクが開始されないことを検証します。
    ///
    /// 責務: `DemoOBDAdapterIdentifierPolicy` に該当するBLE設定が常駐リンクへ渡らないことを確認します。
    func testDemoBLEPreferenceDoesNotStartResidentLink() {
        let demoBLE = DefaultAdapterPreference(
            adapterID: "demo-ble",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "Demo BLE",
            systemIdentifier: DemoOBDAdapterIdentifierPolicy.bluetoothSystemIdentifiers[0]
        )
        let harness = makeHarness(defaultAdapter: demoBLE)
        harness.startSignedIn()

        XCTAssertTrue(harness.link.startedPreferences.isEmpty)
        XCTAssertEqual(harness.useCase.state, .standby)
    }

    /// `.terminal`（`.retryLimitExceeded`）からの復帰が前面復帰・手動終了・設定変更のトリガーで動作し、恒久エラーは対象外であることを検証します。
    ///
    /// 責務: `.retryLimitExceeded` で `[.stopLink, .startLink]` が出ること、`.invalidIdentifier`・`.unknownUARTProfile` で出ないことを確認します。
    func testRecoverableTerminalTriggersAndPermanentExclusions() {
        let recoverable = F.conditions(linkState: .disconnected(.retryLimitExceeded))
        let expectedEffects: [AdapterLinkSupervisionEffect] = [.stopLink, .startLink(F.blePreference)]

        A.assertResult(
            transition.result(from: .standby, on: .appDidBecomeActive, conditions: recoverable),
            state: .standby,
            effects: expectedEffects
        )
        A.assertResult(
            transition.result(from: .standby, on: .externalAdapterUseEnded, conditions: recoverable),
            state: .standby,
            effects: expectedEffects
        )
        A.assertResult(
            transition.result(from: .standby, on: .operatingConditionsChanged, conditions: recoverable),
            state: .standby,
            effects: expectedEffects
        )

        for permanent in [AdapterLinkDisconnectReason.invalidIdentifier, .unknownUARTProfile] {
            let permanentConditions = F.conditions(linkState: .disconnected(permanent))
            for event: AdapterLinkSupervisionEvent in [.appDidBecomeActive, .externalAdapterUseEnded, .operatingConditionsChanged] {
                A.assertIgnored(
                    transition.result(from: .standby, on: event, conditions: permanentConditions),
                    from: .standby,
                    "\(permanent) \(event)"
                )
            }
        }
    }

    /// `UseCase` 上で `.retryLimitExceeded` 発生後に前面復帰すると常駐リンクが再起動されることを検証します。
    ///
    /// 責務: `link.stop()` と `link.start(preference:)` の再実行を確認します。
    func testUseCaseRestartsLinkOnForegroundAfterRetryLimitExceeded() {
        let harness = makeHarness()
        harness.startSignedIn()
        harness.link.emit(.disconnected(.retryLimitExceeded))

        harness.useCase.appDidBecomeActive()

        XCTAssertEqual(harness.link.stopCount, 1)
        XCTAssertEqual(harness.link.startedPreferences, [F.blePreference, F.blePreference])
    }

    /// 車両確認中に `VehicleResponseConfirmationError.needsReinitialization` を受けると `extendedConfirmationInterval` 後に `ATZ` 再初期化し、10分窓を延長しないことを検証します。
    ///
    /// 責務: 背面で10分窓の残りわずかまたは窓切れ状態でも、再初期化後に窓を無限延長せず継続することを確認します。
    func testConfirmingVehicleNeedsReinitializationWithoutExtendingWindow() async throws {
        let harness = makeHarness()
        harness.startSignedIn()
        try await harness.makeLinkReady()
        try await harness.finishInitialization()

        // 基準時刻から 601 秒（10分窓切れ）経過後に needsReinitialization を返す
        harness.clock.now = F.date(601)
        vehicleConfirmationThrowNeedsReinitialization(harness)
        try await harness.wait("再初期化待機の開始") { harness.clock.sleeps.pendingCount == 1 }

        XCTAssertEqual(harness.clock.requestedDurations, [.seconds(5)])
        guard case let .confirmingVehicle(waiting) = harness.useCase.state else {
            return XCTFail("期待状態 .confirmingVehicle と異なる: \(harness.useCase.state)")
        }
        XCTAssertTrue(waiting.needsAdapterReinitialization)
        XCTAssertEqual(waiting.windowEndsAt, F.date(600))

        let initCalls = harness.initialization.responses.callCount
        harness.clock.now = F.date(606)
        harness.clock.sleeps.resumeOldest(with: .success(()))
        try await harness.wait("ATZ 再初期化") { harness.initialization.responses.callCount == initCalls + 1 }

        try await harness.finishInitialization(with: F.otherEvidence)
        guard case let .confirmingVehicle(resumed) = harness.useCase.state else {
            return XCTFail("期待状態 .confirmingVehicle と異なる: \(harness.useCase.state)")
        }
        XCTAssertFalse(resumed.needsAdapterReinitialization)
        XCTAssertEqual(resumed.windowEndsAt, F.date(600), "背面再初期化で10分窓を延長してはならない")
        XCTAssertEqual(resumed.adapterProbeEvidence, F.otherEvidence)
    }

    /// 抑止中見張り中に `VehicleResponseConfirmationError.needsReinitialization` を受けても抑止状態と無応答回数を壊さず、専用再初期化で見張りを再開することを検証します。
    ///
    /// 責務: `.heldAfterUserStop` が `.initializing` へ戻って自動記録を誤再開しないことと、無応答回数保持を確認します。
    func testHeldAfterUserStopNeedsReinitializationPreservesHoldAndRestartsWatch() async throws {
        let harness = makeHarness(isAutomaticRecordingEnabled: true)
        let sameEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: F.blePreference.systemIdentifier,
            displayName: F.blePreference.displayName
        )
        harness.startSignedIn()
        harness.link.emit(.ready)
        harness.useCase.externalAdapterUseDidBegin()
        let statesCountBeforeHold = harness.observedStates.count
        harness.clock.now = F.date(100)
        harness.useCase.externalAdapterUseDidEnd(recordingEndReason: .userDisconnected, endpoint: sameEndpoint)

        try await harness.wait("手動切断直後の見張り確認") { harness.vehicleResponse.timeouts.count == 1 }
        XCTAssertEqual(harness.vehicleResponse.timeouts, [.heldWatch])

        // 1回目無応答 → 2回目で needsReinitialization 発生
        harness.clock.now = F.date(102)
        harness.vehicleResponse.responses.resumeOldest(with: .success(.noResponse))
        try await harness.wait("2回目見張り確認") { harness.vehicleResponse.timeouts.count == 2 }

        harness.clock.now = F.date(104)
        vehicleConfirmationThrowNeedsReinitialization(harness)
        try await harness.wait("見張り再初期化待機") { harness.clock.sleeps.pendingCount == 1 }

        XCTAssertTrue(harness.useCase.state.isHeldAfterUserStop)
        let statesDuringHold = harness.observedStates.dropFirst(statesCountBeforeHold)
        XCTAssertFalse(statesDuringHold.contains { if case .initializing = $0 { true } else { false } })

        let initCalls = harness.initialization.responses.callCount
        harness.clock.now = F.date(109)
        harness.clock.sleeps.resumeOldest(with: .success(()))
        try await harness.wait("見張り専用 ATZ 再初期化") { harness.initialization.responses.callCount == initCalls + 1 }

        harness.initialization.responses.resumeOldest(with: .success(F.evidence))
        try await harness.wait("再初期化後の見張り再開") { harness.vehicleResponse.timeouts.count == 3 }

        XCTAssertEqual(harness.vehicleResponse.timeouts.last, .heldWatch)
        XCTAssertTrue(harness.recordingControl.startRequests.isEmpty)
        guard case let .heldAfterUserStop(watch) = harness.useCase.state else {
            return XCTFail("抑止状態が維持されていません: \(harness.useCase.state)")
        }
        XCTAssertEqual(watch.consecutiveNoResponses, 1)
        XCTAssertFalse(watch.needsAdapterReinitialization)
    }

    /// 手動切断時に別アダプターであれば `.heldAfterUserStop` へ入らず、`.standby` から通常初期化へ進むことを検証します。
    ///
    /// 責務: 同一アダプター厳格照合の否定側（別アダプター時は見張りに入らない）を確認します。
    func testExternalAdapterUseEndedWithDifferentAdapterDoesNotEnterHeldWatch() async throws {
        let harness = makeHarness()
        let otherEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: F.otherBLEPreference.systemIdentifier,
            displayName: F.otherBLEPreference.displayName
        )
        harness.startSignedIn()
        harness.link.emit(.ready)
        harness.useCase.externalAdapterUseDidBegin()

        let initCalls = harness.initialization.responses.callCount
        harness.useCase.externalAdapterUseDidEnd(recordingEndReason: .userDisconnected, endpoint: otherEndpoint)
        try await harness.wait("別アダプター時の通常初期化") { harness.initialization.responses.callCount == initCalls + 1 }

        XCTAssertFalse(harness.useCase.state.isHeldAfterUserStop)
    }

    /// 純粋遷移において、同一アダプターの手動切断時は直接 `.heldAfterUserStop(.watching)` と `[.confirmVehicle(.heldWatch)]` になり、
    /// 別アダプター時は `.standby` へ戻ることを検証します。
    ///
    /// 責務: `AdapterLinkSupervisionTransition` の `externalAdapterUseEnded` 分岐を直接確認します。
    func testPureTransitionExternalUserStopEntersWatchingImmediatelyForSameAdapterOnly() {
        let sameEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: F.blePreference.systemIdentifier,
            displayName: F.blePreference.displayName
        )
        let otherEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: F.otherBLEPreference.systemIdentifier,
            displayName: F.otherBLEPreference.displayName
        )

        let sameConditions = AdapterLinkSupervisionConditions(
            isSupervisionStarted: true,
            isSignedIn: true,
            defaultAdapterPreference: F.blePreference,
            linkPreference: F.blePreference,
            linkState: .ready,
            now: F.referenceDate,
            isExternalAdapterUseActive: false,
            externalAdapterUseEndReason: .userDisconnected,
            externalAdapterUseEndpoint: sameEndpoint
        )
        let sameResult = transition.result(from: .standby, on: .externalAdapterUseEnded, conditions: sameConditions)
        let expectedWatch = AdapterLinkHeldWatch(
            consecutiveNoResponses: 0,
            phase: .watching(endsAt: F.referenceDate.addingTimeInterval(AdapterLinkSupervisionTiming.standard.heldWatchLimit))
        )
        A.assertResult(sameResult, state: .heldAfterUserStop(expectedWatch), effects: [.confirmVehicle(.heldWatch)])

        let differentConditions = AdapterLinkSupervisionConditions(
            isSupervisionStarted: true,
            isSignedIn: true,
            defaultAdapterPreference: F.blePreference,
            linkPreference: F.blePreference,
            linkState: .ready,
            now: F.referenceDate,
            isExternalAdapterUseActive: false,
            externalAdapterUseEndReason: .userDisconnected,
            externalAdapterUseEndpoint: otherEndpoint
        )
        let differentResult = transition.result(from: .standby, on: .externalAdapterUseEnded, conditions: differentConditions)
        A.assertResult(differentResult, state: .initializing(linkReadyAt: F.referenceDate), effects: [.initializeAdapter])
    }

    /// `0902` 読取で非VINの `obdIdentifier` が返った場合、`AdapterLinkRecordingStartRequest.obdIdentifier` まで伝播することを検証します。
    ///
    /// 責務: `AdapterLinkSupervisionOperationRunner` と `AdapterLinkRecordingTransition` の非VIN識別子伝播を確認します。
    func testNonVINOBDIdentifierPropagatesToRecordingStartRequest() async throws {
        let stubReader = VehicleIdentifierReaderStub(
            identifier: AdapterLinkVehicleIdentifier(vin: nil, obdIdentifier: "ZD8-FRAME-001")
        )
        let store = AdapterLinkSupervisionDefaultAdapterPreferenceStore(preference: F.blePreference)
        let initialization = AdapterLinkInitializationFake()
        let vehicleResponse = VehicleResponseConfirmationFake()
        let recordingControl = AdapterLinkRecordingControlSpy()
        let clock = AdapterLinkSupervisionClockFake(now: F.referenceDate)
        let link = AdapterLinkFake()
        let useCase = AdapterLinkSupervisionUseCase(
            link: link,
            defaultAdapterPreference: DefaultAdapterPreferenceUseCase(preferencePort: store),
            initialization: initialization,
            vehicleResponse: vehicleResponse,
            vinReader: stubReader,
            notifications: VehicleDetectionNotificationSpy(),
            automaticRecordingPreference: AutomaticRecordingPreferenceFake(isEnabled: true),
            recordingControl: recordingControl,
            clock: clock
        )
        defer {
            initialization.responses.failAllPending()
            vehicleResponse.responses.failAllPending()
            clock.sleeps.failAllPending()
        }

        useCase.authenticationDidChange(isSignedIn: true)
        useCase.start()
        link.emit(.ready)
        try await BLEBoundedWaiter.waitUntil("初期化") { initialization.responses.callCount == 1 }
        initialization.responses.resumeOldest(with: .success(F.evidence))
        try await BLEBoundedWaiter.waitUntil("確認") { vehicleResponse.timeouts.count == 1 }
        vehicleResponse.responses.resumeOldest(with: .success(.responding))
        try await BLEBoundedWaiter.waitUntil("記録開始要求") { recordingControl.startRequests.count == 1 }

        XCTAssertNil(recordingControl.startRequests[0].vin)
        XCTAssertEqual(recordingControl.startRequests[0].obdIdentifier, "ZD8-FRAME-001")
    }

    /// リンク未確立または `.terminal` 状態の同一アダプター手動切断時、`.heldAfterUserStop(.awaitingLink)` へ移行し復旧可能なら再起動することを検証します。
    ///
    /// 責務: 非 `ready` 中の同一アダプター手動切断でのリンク待ち保持と、リンク解除済み時は `.standby` へ戻ることを確認します。
    func testPureTransitionExternalUserStopEntersAwaitingLinkWhenLinkNotReady() {
        let sameEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: F.blePreference.systemIdentifier,
            displayName: F.blePreference.displayName
        )
        let recoverableConditions = F.conditions(
            isSignedIn: true,
            defaultAdapterPreference: F.blePreference,
            linkPreference: F.blePreference,
            linkState: .disconnected(.retryLimitExceeded),
            now: F.referenceDate,
            isExternalAdapterUseActive: false,
            externalAdapterUseEndReason: .userDisconnected,
            externalAdapterUseEndpoint: sameEndpoint
        )
        let awaitingLink = AdapterLinkHeldWatch.awaitingLink(userStoppedAt: F.referenceDate)
        A.assertResult(
            transition.result(from: .standby, on: .externalAdapterUseEnded, conditions: recoverableConditions),
            state: .heldAfterUserStop(awaitingLink),
            effects: [.stopLink, .startLink(F.blePreference)]
        )

        let connectingConditions = F.conditions(
            isSignedIn: true,
            defaultAdapterPreference: F.blePreference,
            linkPreference: F.blePreference,
            linkState: .connecting,
            now: F.referenceDate,
            isExternalAdapterUseActive: false,
            externalAdapterUseEndReason: .userDisconnected,
            externalAdapterUseEndpoint: sameEndpoint
        )
        A.assertResult(
            transition.result(from: .standby, on: .externalAdapterUseEnded, conditions: connectingConditions),
            state: .heldAfterUserStop(awaitingLink),
            effects: []
        )

        let noLinkConditions = F.conditions(
            isSignedIn: true,
            defaultAdapterPreference: F.blePreference,
            linkPreference: nil,
            linkState: .idle,
            now: F.referenceDate,
            isExternalAdapterUseActive: false,
            externalAdapterUseEndReason: .userDisconnected,
            externalAdapterUseEndpoint: sameEndpoint
        )
        A.assertResult(
            transition.result(from: .standby, on: .externalAdapterUseEnded, conditions: noLinkConditions),
            state: .standby,
            effects: []
        )
    }

    private func vehicleConfirmationThrowNeedsReinitialization(_ harness: AdapterLinkSupervisionHarness) {
        harness.vehicleResponse.responses.resumeOldest(
            with: .failure(VehicleResponseConfirmationError.needsReinitialization)
        )
    }
}

/// 非VIN `obdIdentifier` を含む `AdapterLinkVehicleIdentifier` を返すテスト用リーダーです。
@MainActor
private final class VehicleIdentifierReaderStub: VehicleIdentificationNumberReadingPort {
    private let identifier: AdapterLinkVehicleIdentifier

    init(identifier: AdapterLinkVehicleIdentifier) {
        self.identifier = identifier
    }

    func readVehicleIdentificationNumber() async throws -> String? {
        identifier.vin
    }

    func readVehicleIdentifier() async throws -> AdapterLinkVehicleIdentifier {
        identifier
    }
}
