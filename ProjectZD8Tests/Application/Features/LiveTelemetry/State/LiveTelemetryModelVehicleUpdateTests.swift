import Foundation
import XCTest
@testable import ProjectZD8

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
}
