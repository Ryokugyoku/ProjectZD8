import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `LiveTelemetryAcquisitionLoadTracker` のインメモリ積算・構成更新・負時間クランプ・4条件ガードを検証します。
final class LiveTelemetryAcquisitionLoadTrackerTests: XCTestCase {
    /// 初期状態ではすべて0/falseであり、サマリーのレート・平均周回時間も `nil` になることを検証します。
    ///
    /// 責務: 0バッチ・0秒の初期状態で `0` 捏造や誤報を出さないことを確認します。
    func testInitialStateProducesEmptySummary() {
        let tracker = LiveTelemetryAcquisitionLoadTracker()

        XCTAssertEqual(tracker.validElapsedSeconds, 0)
        XCTAssertEqual(tracker.completedBatchCount, 0)
        XCTAssertFalse(tracker.hasExtendedHeaderPID)
        XCTAssertEqual(tracker.activePIDCount, 0)
        XCTAssertEqual(tracker.highFrequencyPIDCount, 0)

        let summary = tracker.makeSummary()
        XCTAssertEqual(summary.validElapsedSeconds, 0)
        XCTAssertEqual(summary.completedBatchCount, 0)
        XCTAssertNil(summary.averageRoundDurationSeconds)
        XCTAssertNil(summary.effectiveStandardHighRateHz)
        XCTAssertFalse(summary.hasExtendedHeaderPID)
        XCTAssertEqual(summary.activePIDCount, 0)
        XCTAssertEqual(summary.highFrequencyPIDCount, 0)
        XCTAssertFalse(summary.isRateDegradedOrHighLoad)
    }

    /// `recordCompletedRound` が完了バッチ経過時間を積算し、負の経過時間を0にクランプすることを検証します。
    ///
    /// 責務: 複数周回の積算と時計逆行時の負時間クランプ（件数のみ増加）を確認します。
    func testRecordCompletedRoundAccumulatesAndClampsNegativeElapsed() {
        var tracker = LiveTelemetryAcquisitionLoadTracker()
        tracker.reset(definitions: [makeDefinition(pid: 0x0C, pollingTier: .high)])
        let base = Date(timeIntervalSince1970: 1_000)

        tracker.recordCompletedRound(startedAt: base, completedAt: base.addingTimeInterval(1.5))
        tracker.recordCompletedRound(startedAt: base.addingTimeInterval(10), completedAt: base.addingTimeInterval(7))
        tracker.recordCompletedRound(startedAt: base.addingTimeInterval(20), completedAt: base.addingTimeInterval(22.5))

        XCTAssertEqual(tracker.completedBatchCount, 3)
        XCTAssertEqual(tracker.validElapsedSeconds, 4.0, accuracy: 1e-9)

        let summary = tracker.makeSummary()
        XCTAssertEqual(summary.completedBatchCount, 3)
        XCTAssertEqual(summary.averageRoundDurationSeconds ?? -1, 4.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(summary.effectiveStandardHighRateHz ?? -1, 3.0 / 4.0, accuracy: 1e-9)
    }

    /// `updateConfiguration` が `header` のみで拡張ヘッダーを判定し、`responseHeader` のみでは `false` とすることを検証します。
    ///
    /// 責務: 送信ヘッダー有無・有効PID数・実効 `.high` 件数の算出、および `.high` 0件時の `effectiveStandardHighRateHz == nil` を確認します。
    func testUpdateConfigurationDistinguishesHeaderFromResponseHeaderAndCountsHighFrequency() {
        var tracker = LiveTelemetryAcquisitionLoadTracker()
        let responseHeaderOnly = makeDefinition(
            service: 0x01,
            pid: 0x05,
            header: nil,
            responseHeader: 0x7E8,
            pollingTier: .normal
        )
        let lowTier = makeDefinition(service: 0x01, pid: 0x0F, pollingTier: .low)
        tracker.updateConfiguration(definitions: [responseHeaderOnly, lowTier])

        XCTAssertFalse(tracker.hasExtendedHeaderPID)
        XCTAssertEqual(tracker.activePIDCount, 2)
        XCTAssertEqual(tracker.highFrequencyPIDCount, 0)

        tracker.recordCompletedRound(
            startedAt: Date(timeIntervalSince1970: 100),
            completedAt: Date(timeIntervalSince1970: 102)
        )
        let zeroHighSummary = tracker.makeSummary()
        XCTAssertNil(zeroHighSummary.effectiveStandardHighRateHz)
        XCTAssertEqual(zeroHighSummary.averageRoundDurationSeconds ?? -1, 2.0, accuracy: 1e-9)

        // 送信 header あり + 標準高頻度（pollingTier: .normal でも実効 .high）+ 明示 .high
        let extendedHigh = makeDefinition(service: 0x22, pid: 0x1001, header: 0x7E0, pollingTier: .high)
        let standardPromoted = makeDefinition(service: 0x01, pid: 0x0C, pollingTier: .normal)
        tracker.updateConfiguration(definitions: [responseHeaderOnly, extendedHigh, standardPromoted])

        XCTAssertTrue(tracker.hasExtendedHeaderPID)
        XCTAssertEqual(tracker.activePIDCount, 3)
        XCTAssertEqual(tracker.highFrequencyPIDCount, 2)
    }

    /// 誤報防止4条件ANDガードの成立と各条件の単独不成立、および `reset` による完全初期化を検証します。
    ///
    /// 責務: 時間・件数・レート/周回遅延・高負荷寄与の4条件境界と `reset(definitions:)` の再初期化を確認します。
    func testFourConditionGuardAndResetBehavior() {
        var tracker = LiveTelemetryAcquisitionLoadTracker()
        let extended = makeDefinition(service: 0x22, pid: 0x1234, header: 0x7E0, pollingTier: .high)
        let normal = makeDefinition(service: 0x01, pid: 0x05, pollingTier: .normal)
        let base = Date(timeIntervalSince1970: 1_000)

        // 条件1不成立: 10バッチだが 179.9秒 (< 180s)
        tracker.reset(definitions: [extended])
        for index in 0..<9 {
            let start = base.addingTimeInterval(Double(index) * 18.0)
            tracker.recordCompletedRound(startedAt: start, completedAt: start.addingTimeInterval(18.0))
        }
        tracker.recordCompletedRound(
            startedAt: base.addingTimeInterval(200.0),
            completedAt: base.addingTimeInterval(217.9)
        )
        XCTAssertEqual(tracker.completedBatchCount, 10)
        XCTAssertEqual(tracker.validElapsedSeconds, 179.9, accuracy: 1e-6)
        XCTAssertFalse(tracker.makeSummary().isRateDegradedOrHighLoad)

        // 10秒追加 -> 189.9s >= 180s、11バッチ >= 10、レート < 1Hz、拡張ヘッダーあり -> 4条件成立
        tracker.recordCompletedRound(
            startedAt: base.addingTimeInterval(300.0),
            completedAt: base.addingTimeInterval(310.0)
        )
        XCTAssertTrue(tracker.makeSummary().isRateDegradedOrHighLoad)

        // reset で積算値がクリアされ、低負荷構成に切り替わる
        tracker.reset(definitions: [normal])
        XCTAssertEqual(tracker.validElapsedSeconds, 0)
        XCTAssertEqual(tracker.completedBatchCount, 0)
        XCTAssertFalse(tracker.hasExtendedHeaderPID)
        XCTAssertEqual(tracker.activePIDCount, 1)
        XCTAssertEqual(tracker.highFrequencyPIDCount, 0)
        XCTAssertFalse(tracker.makeSummary().isRateDegradedOrHighLoad)

        // 高負荷寄与なし（拡張なし・active 1件・high 0件）なら時間/件数/遅延が揃っても false
        for index in 0..<10 {
            let start = base.addingTimeInterval(Double(index) * 20.0)
            tracker.recordCompletedRound(startedAt: start, completedAt: start.addingTimeInterval(20.0))
        }
        XCTAssertFalse(tracker.makeSummary().isRateDegradedOrHighLoad)
    }

    private func makeDefinition(
        service: UInt8 = 0x01,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        pollingTier: OBDPIDPollingTier
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            nameKey: "test.pid.\(pid)",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: pollingTier,
            sourceURI: "test://tracker",
            revision: 1
        )
    }
}
