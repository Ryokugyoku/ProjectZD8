import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetryAcquisitionLoop` のインメモリ負荷要約生成・`.loadSummaryUpdated` 送出・世代一致ガードを検証します。
@MainActor
final class LiveTelemetryAcquisitionLoopLoadSummaryTests: XCTestCase {
    private var fixture: LiveTelemetryAcquisitionLoopFixture?

    override func tearDown() async throws {
        await fixture?.tearDown()
        fixture = nil
        try await super.tearDown()
    }

    /// 周回完了後に `stop(reason:)` を呼ぶと `.loadSummaryUpdated` が流れ、`stoppedLoadSummary` が世代一致で返ることを検証します。
    ///
    /// 責務: 完了周回の経過時間とPID構成から負荷要約が算出され、未開始世代や `termination == nil` では `nil` になることを確認します。
    func testStopEmitsLoadSummaryAndGuardsGenerationAndNilTermination() async throws {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture

        // 未開始時は termination == nil で必ず nil
        let initialNil = await fixture.loop.stoppedLoadSummary(forGeneration: 1, termination: nil)
        XCTAssertNil(initialNil)

        let extended = OBDPIDDefinition(
            service: 0x22,
            pid: 0x1001,
            header: 0x7E0,
            nameKey: "test.ext",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: .high,
            sourceURI: "test://loop",
            revision: 1
        )
        let collector = await fixture.start(generation: 1, definitions: [extended])
        await fixture.waitForSentRequests(1)
        fixture.dates.set(fixture.dates.now().addingTimeInterval(2.5))
        await fixture.telemetry.release(.responded([10]))
        await fixture.waitForSentRequests(2)

        let termination = await fixture.stopLoop()
        _ = await fixture.waitForTermination(of: collector)

        XCTAssertEqual(termination, .stopped)
        let emitted = collector.events.compactMap {
            if case let .loadSummaryUpdated(summary) = $0 { summary } else { nil }
        }
        XCTAssertEqual(emitted.count, 1)
        let expected = try XCTUnwrap(emitted.first)
        XCTAssertEqual(expected.completedBatchCount, 1)
        XCTAssertEqual(expected.validElapsedSeconds, 2.5, accuracy: 1e-6)
        XCTAssertTrue(expected.hasExtendedHeaderPID)
        XCTAssertEqual(expected.activePIDCount, 1)
        XCTAssertEqual(expected.highFrequencyPIDCount, 1)

        // 世代1 + termination != nil は一致、世代不一致・termination == nil は nil（[Medium-1] ガード）
        let matched = await fixture.loop.stoppedLoadSummary(forGeneration: 1, termination: termination)
        XCTAssertEqual(matched, expected)
        let mismatchedGeneration = await fixture.loop.stoppedLoadSummary(forGeneration: 2, termination: termination)
        XCTAssertNil(mismatchedGeneration)
        let nilTermination = await fixture.loop.stoppedLoadSummary(forGeneration: 1, termination: nil)
        XCTAssertNil(nilTermination)
    }

    /// 猶予切れ終了でも終了直前に `.loadSummaryUpdated` が発行されることを検証します。
    ///
    /// 責務: 手動停止以外の自然終了（リンク断の猶予切れ）でもインメモリ負荷要約イベントが生成されることを確認します。
    func testGracePeriodExpiryEmitsLoadSummaryUpdated() async throws {
        let fixture = LiveTelemetryAcquisitionLoopFixture()
        self.fixture = fixture
        let definitions = LiveTelemetryTestDefinitions.standard([0x0C])
        let collector = await fixture.start(generation: 3, definitions: definitions)

        await fixture.waitForSentRequests(1)
        fixture.dates.set(fixture.dates.now().addingTimeInterval(1.0))
        await fixture.telemetry.release(.responded([0x20]))

        // 2周回目でリンク断 → 猶予切れ復帰不可
        await fixture.waitForSentRequests(2)
        await fixture.telemetry.release(.transportFailure)
        await LiveTelemetryBoundedWaiter.waitUntil("猶予待機") { !fixture.deadlineWaiter.pendingDeadlines.isEmpty }
        fixture.clock.advance(byNanoseconds: 180 * 1_000_000_000 + 1)
        fixture.deadlineWaiter.releaseAll()

        let termination = await fixture.waitForTermination(of: collector)
        XCTAssertEqual(termination, .gracePeriodExpired(cause: .linkLost, lastReceivedAt: LiveTelemetryAcquisitionLoopFixture.fixedNow.addingTimeInterval(1.0)))

        let emitted = collector.events.compactMap {
            if case let .loadSummaryUpdated(summary) = $0 { summary } else { nil }
        }
        XCTAssertEqual(emitted.count, 1)
        XCTAssertEqual(emitted.first?.completedBatchCount, 1)
        XCTAssertEqual(emitted.first?.validElapsedSeconds ?? -1, 1.0, accuracy: 1e-6)
    }
}
