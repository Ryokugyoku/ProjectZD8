import Foundation
import XCTest
@testable import ZD8Domain

/// `AdaptiveTelemetryGapPolicy` の適応途絶上限・統計算出・結合許容窓・描画切断しきい値を検証します。
final class AdaptiveTelemetryGapPolicyTests: XCTestCase {
    private let baseDate = Date(timeIntervalSinceReferenceDate: 1_000_000)

    /// `.slowThermalOrState` の下限 5.0 秒・中間値・41 秒間隔・上限 90.0 秒クランプを検証します。
    ///
    /// 責務: 低頻度指標で `medianGap * 2.5` が `[5.0, 90.0]` にクランプされ、41 秒間隔が途絶扱いにならないことを確認します。
    func testSlowThermalOrStateBoundsAndFortyOneSecondInterval() {
        let lowEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 1.0, 2.0]),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(lowEval.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(lowEval.maxGapSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(lowEval.profile, .slowThermalOrState)

        let midEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 10.0, 20.0]),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(midEval.medianGapSeconds ?? -1, 10.0, accuracy: 1e-9)
        XCTAssertEqual(midEval.maxGapSeconds, 25.0, accuracy: 1e-9)

        let exactUpperEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 36.0, 72.0]),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(exactUpperEval.maxGapSeconds, 90.0, accuracy: 1e-9)

        let fortyOneEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 41.0, 82.0]),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(fortyOneEval.medianGapSeconds ?? -1, 41.0, accuracy: 1e-9)
        XCTAssertEqual(fortyOneEval.p95GapSeconds ?? -1, 41.0, accuracy: 1e-9)
        XCTAssertEqual(fortyOneEval.maxGapSeconds, 90.0, accuracy: 1e-9)
        XCTAssertEqual(
            fortyOneEval.samplingNote,
            "実測中央サンプリング間隔 約 41.0 秒に基づく補間限界あり"
        )
    }

    /// `.highFrequencyControl` の下限 8.0 秒・中間値・上限 15.0 秒クランプを検証します。
    ///
    /// 責務: 高頻度指標で `medianGap * 3.5` が `[8.0, 15.0]` に収まることを確認します。
    func testHighFrequencyControlBoundsAndIntermediate() {
        let lowEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 1.0, 2.0]),
            profile: .highFrequencyControl
        )
        XCTAssertEqual(lowEval.maxGapSeconds, 8.0, accuracy: 1e-9)
        XCTAssertEqual(lowEval.profile, .highFrequencyControl)

        let midEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 3.0, 6.0]),
            profile: .highFrequencyControl
        )
        XCTAssertEqual(midEval.medianGapSeconds ?? -1, 3.0, accuracy: 1e-9)
        XCTAssertEqual(midEval.maxGapSeconds, 10.5, accuracy: 1e-9)

        let highEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 5.0, 10.0]),
            profile: .highFrequencyControl
        )
        XCTAssertEqual(highEval.maxGapSeconds, 15.0, accuracy: 1e-9)
    }

    /// 0 点・1 点・同一時刻・逆順時刻・非有限時刻での防御的挙動を検証します。
    ///
    /// 責務: サンプル不足や異常時刻でもクラッシュや不正積分せず安全な既定値と `0.0` 秒列を返すことを確認します。
    func testEmptySingleEqualReversedAndNonFiniteTimestamps() {
        let empty = AdaptiveTelemetryGapPolicy.reliableDurations(timestamps: [], profile: .slowThermalOrState)
        XCTAssertEqual(empty.durations, [])
        XCTAssertNil(empty.evaluation.medianGapSeconds)
        XCTAssertNil(empty.evaluation.p95GapSeconds)
        XCTAssertNil(empty.evaluation.samplingNote)
        XCTAssertEqual(empty.evaluation.maxGapSeconds, 5.0, accuracy: 1e-9)

        let single = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: makeTimestamps(offsets: [0.0]),
            profile: .highFrequencyControl
        )
        XCTAssertEqual(single.durations, [0.0])
        XCTAssertNil(single.evaluation.medianGapSeconds)
        XCTAssertNil(single.evaluation.p95GapSeconds)
        XCTAssertNil(single.evaluation.samplingNote)
        XCTAssertEqual(single.evaluation.maxGapSeconds, 8.0, accuracy: 1e-9)

        let equalTimes = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: makeTimestamps(offsets: [10.0, 10.0, 10.0]),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(equalTimes.durations, [0.0, 0.0, 0.0])
        XCTAssertNil(equalTimes.evaluation.medianGapSeconds)
        XCTAssertNil(equalTimes.evaluation.samplingNote)

        let reversed = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: makeTimestamps(offsets: [4.0, 0.0, 2.0]),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(reversed.evaluation.medianGapSeconds ?? -1, 2.0, accuracy: 1e-9)
        XCTAssertEqual(reversed.durations, [0.0, 2.0, 0.0])

        let nanDate = Date(timeIntervalSinceReferenceDate: .nan)
        let infDate = Date(timeIntervalSinceReferenceDate: .infinity)
        let withNonFinite = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: [baseDate, nanDate, baseDate.addingTimeInterval(2.0), baseDate.addingTimeInterval(4.0), infDate],
            profile: .slowThermalOrState
        )
        XCTAssertEqual(withNonFinite.evaluation.medianGapSeconds ?? -1, 2.0, accuracy: 1e-9)
        XCTAssertEqual(withNonFinite.durations, [0.0, 0.0, 2.0, 0.0, 0.0])
    }

    /// `dt == maxGap` 算入・`dt == maxGap + 0.001` 除外と `p95Gap` 算出を検証します。
    ///
    /// 責務: 途絶しきい値境界の厳密な算入/除外と 95 パーセンタイル計算が正確であることを確認します。
    func testGapBoundaryInclusionExclusionAndP95Gap() {
        // ギャップ列: [1, 1, 1, 1, 1, 5.0, 5.001] -> 中央値 1.0 -> maxGap = 5.0
        let offsets = [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 10.0, 15.001]
        let (durations, eval) = AdaptiveTelemetryGapPolicy.reliableDurations(
            timestamps: makeTimestamps(offsets: offsets),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(eval.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(eval.maxGapSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(durations.count, 8)
        XCTAssertEqual(durations[5], 5.0, accuracy: 1e-9)
        XCTAssertEqual(durations[6], 0.0, accuracy: 1e-9)
        XCTAssertEqual(durations[7], 0.0, accuracy: 1e-9)

        // 20 ギャップ (1, 2, ..., 20) -> p95Index = round(19 * 0.95) = 18 -> 19.0
        var progressiveOffsets: [TimeInterval] = [0.0]
        for step in 1...20 {
            progressiveOffsets.append(progressiveOffsets.last! + Double(step))
        }
        let progressiveEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: progressiveOffsets),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(progressiveEval.medianGapSeconds ?? -1, 11.0, accuracy: 1e-9)
        XCTAssertEqual(progressiveEval.p95GapSeconds ?? -1, 19.0, accuracy: 1e-9)
    }

    /// `samplingNote` の `nil`・0.1 秒未満分岐・通常秒数フォーマットを検証します。
    ///
    /// 責務: 20Hz 相当の極短間隔で `"約 0.0 秒"` を回避し、通常間隔は小数第 1 位で整形されることを確認します。
    func testSamplingNoteFormatting() {
        let emptyEval = AdaptiveTelemetryGapPolicy.evaluate(timestamps: [], profile: .highFrequencyControl)
        XCTAssertNil(emptyEval.samplingNote)

        let fastEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 0.05, 0.10]),
            profile: .highFrequencyControl
        )
        XCTAssertEqual(fastEval.medianGapSeconds ?? -1, 0.05, accuracy: 1e-9)
        XCTAssertEqual(
            fastEval.samplingNote,
            "実測中央サンプリング間隔 0.1 秒未満に基づく補間限界あり"
        )

        let boundaryEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: makeTimestamps(offsets: [0.0, 0.125, 0.25]),
            profile: .highFrequencyControl
        )
        XCTAssertEqual(
            boundaryEval.samplingNote,
            "実測中央サンプリング間隔 約 0.1 秒に基づく補間限界あり"
        )
    }

    /// `resolveJoinToleranceSeconds` と `chartBreakGapSeconds` の境界値とフォールバックを検証します。
    ///
    /// 責務: 異密度結合窓の拡大・上限 4.5 秒クランプおよび描画切断しきい値の下限 10.0 秒保証を確認します。
    func testResolveJoinToleranceSecondsAndChartBreakGapSeconds() {
        XCTAssertEqual(
            AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(denseP95GapSeconds: nil),
            2.5,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(denseP95GapSeconds: 2.5),
            2.5,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(denseP95GapSeconds: 3.0),
            3.6,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(denseP95GapSeconds: 4.0),
            4.5,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(denseP95GapSeconds: .nan),
            2.5,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(
                denseP95GapSeconds: 2.0,
                defaultWindowSeconds: 1.8
            ),
            1.8,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            AdaptiveTelemetryGapPolicy.resolveJoinToleranceSeconds(
                denseP95GapSeconds: 2.0,
                defaultWindowSeconds: 0.0
            ),
            2.5,
            accuracy: 1e-9
        )

        XCTAssertEqual(AdaptiveTelemetryGapPolicy.chartBreakGapSeconds(medianGapSeconds: nil), 10.0, accuracy: 1e-9)
        XCTAssertEqual(AdaptiveTelemetryGapPolicy.chartBreakGapSeconds(medianGapSeconds: 0.0), 10.0, accuracy: 1e-9)
        XCTAssertEqual(AdaptiveTelemetryGapPolicy.chartBreakGapSeconds(medianGapSeconds: -1.0), 10.0, accuracy: 1e-9)
        XCTAssertEqual(AdaptiveTelemetryGapPolicy.chartBreakGapSeconds(medianGapSeconds: .infinity), 10.0, accuracy: 1e-9)
        XCTAssertEqual(AdaptiveTelemetryGapPolicy.chartBreakGapSeconds(medianGapSeconds: 2.0), 10.0, accuracy: 1e-9)
        XCTAssertEqual(AdaptiveTelemetryGapPolicy.chartBreakGapSeconds(medianGapSeconds: 4.0), 14.0, accuracy: 1e-9)
    }

    /// `evaluateSessions` がセッション間大空白を除外し、空配列・単一要素セッションでも安全に動作することを検証します。
    ///
    /// 責務: 数時間のセッション間空白が `medianGapSeconds`・`p95GapSeconds`・`maxGapSeconds`・`samplingNote` を汚染しないことを確認します。
    func testEvaluateSessionsIgnoresInterSessionGapsAndHandlesEmptyOrSinglePointSessions() {
        let emptySessions = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: [],
            profile: .highFrequencyControl
        )
        XCTAssertNil(emptySessions.medianGapSeconds)
        XCTAssertNil(emptySessions.p95GapSeconds)
        XCTAssertNil(emptySessions.samplingNote)
        XCTAssertEqual(emptySessions.maxGapSeconds, 8.0, accuracy: 1e-9)

        let singlePointSessions = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: [[], makeTimestamps(offsets: [0.0]), makeTimestamps(offsets: [3_600.0])],
            profile: .slowThermalOrState
        )
        XCTAssertNil(singlePointSessions.medianGapSeconds)
        XCTAssertNil(singlePointSessions.p95GapSeconds)
        XCTAssertNil(singlePointSessions.samplingNote)
        XCTAssertEqual(singlePointSessions.maxGapSeconds, 5.0, accuracy: 1e-9)

        let session1 = makeTimestamps(offsets: [0.0, 1.0, 2.0, 3.0])
        let session2 = makeTimestamps(offsets: [10_800.0, 10_801.0, 10_802.0, 10_804.0])
        let multiEval = AdaptiveTelemetryGapPolicy.evaluateSessions(
            sessionTimestamps: [session1, session2],
            profile: .highFrequencyControl
        )
        XCTAssertEqual(multiEval.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(multiEval.p95GapSeconds ?? -1, 2.0, accuracy: 1e-9)
        XCTAssertEqual(multiEval.maxGapSeconds, 8.0, accuracy: 1e-9)
        XCTAssertEqual(multiEval.samplingNote, "実測中央サンプリング間隔 約 1.0 秒に基づく補間限界あり")

        // 単一配列に平坦化するとセッション間空白 10797 秒が p95 へ混入する対比を確認
        let flatEval = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: session1 + session2,
            profile: .highFrequencyControl
        )
        XCTAssertEqual(flatEval.p95GapSeconds ?? -1, 10_797.0, accuracy: 1e-9)
    }

    private func makeTimestamps(offsets: [TimeInterval]) -> [Date] {
        offsets.map { baseDate.addingTimeInterval($0) }
    }
}
