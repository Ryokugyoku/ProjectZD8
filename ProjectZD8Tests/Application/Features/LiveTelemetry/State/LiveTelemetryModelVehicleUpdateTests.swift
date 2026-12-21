import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetryModel` の接続中車両更新(`.vehicleUpdated`)と非アクティブ時停止ガードを検証します。
@MainActor
final class LiveTelemetryModelVehicleUpdateTests: XCTestCase {
    private var fixture: LiveTelemetryModelFixture?

    override func tearDown() async throws {
        await fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    /// 継続取得中に `.vehicleUpdated` を受けると取得ループを止めずに車両コンテキストを更新し、待機・停止中は無視します。
    ///
    /// 責務: 途中登録時の車両コンテキスト同期が進行中セッションのみに反映されることを確認します。
    func testVehicleUpdatedSyncsContextWhileActiveAndIgnoresWhenInactiveOrStopping() async {
        let fixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        self.fixture = fixture
        let updatedContext = LiveTelemetryVehicleContext.registered(
            LiveTelemetryTestDefinitions.vehicleID,
            vehicleModelCode: ZD8VehicleModelPolicy.modelCode
        )

        // 待機中は無視される
        fixture.model.send(.vehicleUpdated(updatedContext))
        XCTAssertNil(fixture.model.state.vehicle)

        // 未登録で取得開始後(.reading / .loaded)はループ再起動なしで車両コンテキストが更新される
        fixture.start(vehicle: .unregistered)
        await fixture.telemetry.waitForSentRequests(1)
        let requestsBefore = fixture.telemetry.sentRequests.count
        fixture.model.send(.vehicleUpdated(updatedContext))
        XCTAssertEqual(fixture.model.state.vehicle, updatedContext)
        XCTAssertEqual(fixture.model.state.phase, .reading)
        XCTAssertEqual(fixture.telemetry.sentRequests.count, requestsBefore)

        // 停止中(.stopping)および終了後(.idle)の .vehicleUpdated は無視される
        fixture.model.send(.stopRequested)
        XCTAssertEqual(fixture.model.state.phase, .stopping)
        fixture.model.send(.vehicleUpdated(.unregistered))
        XCTAssertEqual(fixture.model.state.vehicle, updatedContext)
        await fixture.waitUntil("停止完了") { fixture.model.state.phase == .idle }
    }

    /// 非アクティブ時に停止要求を受けると `stopWhenInactiveDidOccur` が通知され、調停役の `.recording` 滞留を防ぎます。
    ///
    /// 責務: `acquisitionTask == nil && !state.isConnectionActive` 時のガードコールバック発火を確認します。
    func testStopWhenInactiveInvokesStopWhenInactiveCallback() {
        let fixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        self.fixture = fixture
        var inactiveStopCount = 0
        fixture.model.stopWhenInactiveDidOccur = { inactiveStopCount += 1 }

        fixture.model.send(.stopRequested)

        XCTAssertEqual(inactiveStopCount, 1)
        XCTAssertEqual(fixture.model.state.phase, .idle)
        XCTAssertTrue(fixture.notifications.endReasons.isEmpty)
    }

    /// 登録済み車両（型式変更を含む）の `.vehicleUpdated` で旧ループ停止・`sessionWillRestartForVehicleUpdate` 発火・
    /// 表示リセット・新コンテキストでの取得再開が実行されることを検証します。
    ///
    /// 責務: 途中登録または車両情報変更に伴うセッション切替と、古いサンプル（無効化 PID 含む）のクリアを確認します。
    func testRegisteredVehicleUpdateStopsLoopResetsMetricsAndRestartsAcquisition() async {
        let recorder = LiveTelemetryRecordingPortSpy()
        let fixture = LiveTelemetryModelFixture(
            catalog: LiveTelemetryTestDefinitions.standard([0x0C]),
            recorder: recorder
        )
        self.fixture = fixture
        var restartedContexts: [LiveTelemetryVehicleContext] = []
        fixture.model.sessionWillRestartForVehicleUpdate = { context, _ in
            restartedContexts.append(context)
        }

        let initial = LiveTelemetryVehicleContext.registered(LiveTelemetryTestDefinitions.vehicleID, vehicleModelCode: nil)
        fixture.start(vehicle: initial)
        await fixture.telemetry.answer(2) { _ in .responded([0x10]) }
        await fixture.waitUntil("サンプル受信") { fixture.model.state.receivedResponseCount >= 1 && !fixture.model.state.samples.isEmpty }

        let updated = LiveTelemetryVehicleContext.registered(
            LiveTelemetryTestDefinitions.vehicleID,
            vehicleModelCode: ZD8VehicleModelPolicy.modelCode
        )
        let requestsBeforeRestart = fixture.telemetry.sentRequests.count
        fixture.model.send(.vehicleUpdated(updated))

        XCTAssertEqual(fixture.model.state.vehicle, updated)
        XCTAssertTrue(fixture.model.state.samples.isEmpty)
        XCTAssertEqual(fixture.model.state.receivedResponseCount, 0)
        XCTAssertEqual(fixture.model.state.supportedPIDCount, 0)

        await fixture.waitUntil("セッション再起動通知と再取得") {
            restartedContexts == [updated] && fixture.telemetry.sentRequests.count > requestsBeforeRestart
        }
        XCTAssertEqual(fixture.model.state.phase, .reading)
    }

    /// 車両更新による再起動待機中に停止（世代進行）された場合、`sessionWillRestartForVehicleUpdate` を呼ばず
    /// クリーンアップされることを検証します。
    ///
    /// 責務: `restartAcquisitionAfterVehicleUpdate` の早期キャンセル時ガードと後始末を確認します。
    func testEarlyCancellationDuringVehicleUpdateRestartSkipsSessionRestart() async {
        let fixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        self.fixture = fixture
        var restartCount = 0
        fixture.model.sessionWillRestartForVehicleUpdate = { _, _ in restartCount += 1 }

        let initial = LiveTelemetryVehicleContext.registered(LiveTelemetryTestDefinitions.vehicleID, vehicleModelCode: nil)
        fixture.start(vehicle: initial)
        await fixture.telemetry.waitForSentRequests(1)

        // 応答保留中に .vehicleUpdated を送り、直後に .stopRequested で世代を進める
        let updated = LiveTelemetryVehicleContext.registered(
            LiveTelemetryTestDefinitions.vehicleID,
            vehicleModelCode: ZD8VehicleModelPolicy.modelCode
        )
        fixture.model.send(.vehicleUpdated(updated))
        fixture.model.send(.stopRequested)

        await fixture.waitUntil("停止完了") { fixture.model.state.phase == .idle }
        XCTAssertEqual(restartCount, 0)
        XCTAssertEqual(fixture.notifications.endReasons.last, .userDisconnected)
    }
}
