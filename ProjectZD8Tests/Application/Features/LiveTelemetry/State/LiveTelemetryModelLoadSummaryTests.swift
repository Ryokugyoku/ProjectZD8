import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetryModel` における `lastAcquisitionLoadSummary` の同期反映・リセット・準備中停止回帰を検証します。
@MainActor
final class LiveTelemetryModelLoadSummaryTests: XCTestCase {
    private var fixtures: [LiveTelemetryModelFixture] = []

    override func tearDown() async throws {
        for fixture in fixtures { await fixture.tearDown() }
        fixtures.removeAll()
        try await super.tearDown()
    }

    /// 取得完了後に停止すると `state.lastAcquisitionLoadSummary` が同期反映され、新規開始でリセットされることを検証します。
    ///
    /// 責務: 正常セッション終了時の負荷要約設定と、次セッション開始時のクリアを確認します。
    func testStopSyncsLastAcquisitionLoadSummaryAndNewStartResetsIt() async throws {
        let fixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        fixtures.append(fixture)

        fixture.start()
        // recorder なしの登録済み車両では prepareAcquisition が通信せず即座にループ1周目へ入る
        await fixture.telemetry.waitForSentRequests(1)
        fixture.dates.set(fixture.dates.now().addingTimeInterval(2.0))
        await fixture.telemetry.release(.responded([0x20]))
        await fixture.telemetry.waitForSentRequests(2)

        fixture.model.send(.stopRequested)
        await fixture.waitUntil("待機状態") { fixture.model.state.phase == .idle }

        let summary = try XCTUnwrap(fixture.model.state.lastAcquisitionLoadSummary)
        XCTAssertEqual(summary.completedBatchCount, 1)
        XCTAssertEqual(summary.validElapsedSeconds, 2.0, accuracy: 1e-6)
        XCTAssertEqual(summary.highFrequencyPIDCount, 1)

        // 新規開始時に nil へリセットされること
        fixture.start()
        XCTAssertNil(fixture.model.state.lastAcquisitionLoadSummary)
    }

    /// セッション1完了後にセッション2を準備段階で停止しても、セッション1の `lastLoadSummary` が混入しないことを検証します。
    ///
    /// 責務: [Medium-1] 回帰防止として、`acquisitionLoop.start` 前の準備中停止で前世代の負荷要約が `nil` のまま維持されることを確認します。
    func testStoppingSecondSessionDuringPreparationDoesNotLeakFirstSessionSummary() async {
        let fixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        fixtures.append(fixture)

        // セッション1を1バッチ完了させて停止
        fixture.start()
        await fixture.telemetry.waitForSentRequests(1)
        fixture.dates.set(fixture.dates.now().addingTimeInterval(3.0))
        await fixture.telemetry.release(.responded([0x20]))
        await fixture.telemetry.waitForSentRequests(2)
        fixture.model.send(.stopRequested)
        await fixture.waitUntil("セッション1停止") { fixture.model.state.phase == .idle }
        XCTAssertNotNil(fixture.model.state.lastAcquisitionLoadSummary)

        // セッション2を未登録車両で開始し、prepareAcquisition（ビットマップ探索 PID 0x00 応答待ち）中に停止
        let sentBeforeSecond = fixture.telemetry.sentRequests.count
        fixture.start(vehicle: .unregistered)
        XCTAssertNil(fixture.model.state.lastAcquisitionLoadSummary)
        await fixture.telemetry.waitForSentRequests(sentBeforeSecond + 1)
        XCTAssertEqual(fixture.telemetry.sentRequests.last, OBDPIDRequest(service: 0x01, pid: 0x00))

        fixture.model.send(.stopRequested)
        await fixture.waitUntil("セッション2停止") { fixture.model.state.phase == .idle }

        XCTAssertNil(
            fixture.model.state.lastAcquisitionLoadSummary,
            "準備中停止でセッション1の負荷要約がセッション2へ混入してはならない"
        )
    }

    /// 車両更新およびサインアウト時に `state.lastAcquisitionLoadSummary` が確実にリセットされることを検証します。
    ///
    /// 責務: 登録済み車両更新と `.accountSignedOut` によるメモリ消去で旧サマリーが残らないことを確認します。
    func testVehicleUpdateAndAccountSignOutClearLastAcquisitionLoadSummary() async {
        let recorder = LiveTelemetryRecordingPortSpy()
        let fixture = LiveTelemetryModelFixture(
            catalog: LiveTelemetryTestDefinitions.standard([0x0C]),
            recorder: recorder
        )
        fixtures.append(fixture)

        fixture.start(vehicle: .registered(LiveTelemetryTestDefinitions.vehicleID, vehicleModelCode: nil))
        await fixture.telemetry.answer(2) { _ in .responded([0x20]) }
        await fixture.waitUntil("読込済み") { fixture.model.state.phase == .loaded }
        fixture.model.send(.stopRequested)
        await fixture.waitUntil("一旦停止") { fixture.model.state.phase == .idle }
        XCTAssertNotNil(fixture.model.state.lastAcquisitionLoadSummary)

        // 再度取得を開始し、読み込み済み状態で車両コンテキスト変更すると lastAcquisitionLoadSummary がクリアされる
        fixture.model.state.lastAcquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 200,
            completedBatchCount: 20,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        fixture.start(vehicle: .registered(LiveTelemetryTestDefinitions.vehicleID, vehicleModelCode: nil))
        XCTAssertNil(fixture.model.state.lastAcquisitionLoadSummary)
        await fixture.telemetry.answer(2) { _ in .responded([0x20]) }
        await fixture.waitUntil("再読込済み") { fixture.model.state.phase == .loaded }

        fixture.model.state.lastAcquisitionLoadSummary = ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: 200,
            completedBatchCount: 20,
            averageRoundDurationSeconds: 2.0,
            effectiveStandardHighRateHz: 0.5,
            hasExtendedHeaderPID: true,
            activePIDCount: 26,
            highFrequencyPIDCount: 8,
            isRateDegradedOrHighLoad: true
        )
        let updatedVehicle = LiveTelemetryVehicleContext.registered(
            LiveTelemetryTestDefinitions.vehicleID,
            vehicleModelCode: ZD8VehicleModelPolicy.modelCode
        )
        fixture.model.send(.vehicleUpdated(updatedVehicle))
        XCTAssertNil(fixture.model.state.lastAcquisitionLoadSummary)

        // サインアウト停止時は完了後も nil を維持する
        await fixture.waitUntil("新車両で要求開始") { fixture.telemetry.pendingRequest != nil }
        fixture.model.send(.endRequested(.accountSignedOut))
        await fixture.waitUntil("サインアウト停止") { fixture.model.state.phase == .idle }
        XCTAssertNil(fixture.model.state.lastAcquisitionLoadSummary)
    }

    /// 猶予切れなどのループ自然終了時にも `.loadSummaryUpdated` イベント経由で `state.lastAcquisitionLoadSummary` が更新されることを検証します。
    ///
    /// 責務: 手動停止ではなく取得ループ自身の自然終了（`.gracePeriodExpired`）で負荷サマリーが同期反映されることを確認します。
    func testGracePeriodExpiryUpdatesLastAcquisitionLoadSummaryViaEventStream() async throws {
        let fixture = LiveTelemetryModelFixture(catalog: LiveTelemetryTestDefinitions.standard([0x0C]))
        fixtures.append(fixture)

        fixture.start()
        await fixture.telemetry.waitForSentRequests(1)
        fixture.dates.set(fixture.dates.now().addingTimeInterval(2.5))
        await fixture.telemetry.release(.responded([0x20]))

        await fixture.telemetry.waitForSentRequests(2)
        await fixture.telemetry.release(.transportFailure)
        await fixture.waitUntil("一時停止") { fixture.model.state.pauseStatus?.isRecovering == false }

        fixture.dates.set(fixture.dates.now().addingTimeInterval(185))
        fixture.clock.advance(byNanoseconds: 180 * 1_000_000_000 + 1)
        fixture.model.send(.foregroundTransitionOccurred)
        await fixture.waitUntil("接続断の終了") {
            fixture.model.state.phase == .idle && fixture.model.state.failureKey != nil
        }

        XCTAssertEqual(fixture.notifications.endReasons, [.connectionLost])
        let summary = try XCTUnwrap(fixture.model.state.lastAcquisitionLoadSummary)
        XCTAssertEqual(summary.completedBatchCount, 1)
        XCTAssertEqual(summary.validElapsedSeconds, 2.5, accuracy: 1e-6)
        XCTAssertEqual(summary.activePIDCount, 1)
        XCTAssertEqual(summary.highFrequencyPIDCount, 1)
        XCTAssertFalse(summary.hasExtendedHeaderPID)
    }
}
