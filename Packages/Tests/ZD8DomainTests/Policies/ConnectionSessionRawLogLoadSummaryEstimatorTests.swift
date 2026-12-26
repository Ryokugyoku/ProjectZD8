import Foundation
import XCTest
@testable import ZD8Domain

/// `ConnectionSessionRawLogLoadSummaryEstimator` のセグメント／レガシー推定・ページング不変性・定義解決・境界を検証します。
final class ConnectionSessionRawLogLoadSummaryEstimatorTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 複数モノトニックセグメントで区間ギャップを除外し、重複要求で周回数を再構成し、4条件成立時に推定フラグ付きで返すことを検証します。
    ///
    /// 責務: `segmentOrdinal` と `monotonicNanoseconds` の合算・拡張ヘッダー計数・4条件ANDガード成立を確認します。
    func testMonotonicSegmentsExcludeGapsReconstructRoundsAndSetEstimatedFlag() throws {
        // セグメント0: 100s (span 99s + firstElapsed 1s), 10周回 (20エントリで2種PIDを交互記録)
        var entries: [ConnectionSessionRawLogEntry] = []
        for round in 0..<10 {
            let seqBase = Int64(round * 2)
            let monoBase = UInt64(10_000_000_000) + UInt64(round) * 10_000_000_000
            entries.append(monotonicEntry(
                seq: seqBase,
                segment: 0,
                monoNanos: monoBase,
                batchElapsedNanos: 1_000_000_000,
                service: 0x01,
                pid: 0x0C
            ))
            entries.append(monotonicEntry(
                seq: seqBase + 1,
                segment: 0,
                monoNanos: monoBase + 9_000_000_000,
                batchElapsedNanos: 1_000_000_000,
                service: 0x22,
                pid: 0x1001,
                header: 0x7E0
            ))
        }
        // セグメント1: 大きなモノトニックギャップ (+5000s) 後に 100s (span 99s + firstElapsed 1s), 10周回
        for round in 0..<10 {
            let seqBase = Int64(20 + round * 2)
            let monoBase = UInt64(5_100_000_000_000) + UInt64(round) * 10_000_000_000
            entries.append(monotonicEntry(
                seq: seqBase,
                segment: 1,
                monoNanos: monoBase,
                batchElapsedNanos: 1_000_000_000,
                service: 0x01,
                pid: 0x0C
            ))
            entries.append(monotonicEntry(
                seq: seqBase + 1,
                segment: 1,
                monoNanos: monoBase + 9_000_000_000,
                batchElapsedNanos: 1_000_000_000,
                service: 0x22,
                pid: 0x1001,
                header: 0x7E0
            ))
        }

        let extHighDef = makeDefinition(
            service: 0x22,
            pid: 0x1001,
            header: 0x7E0,
            vehicleModelCode: "ZD8",
            pollingTier: .high,
            revision: 1
        )
        let summary = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: entries,
                definitions: [extHighDef],
                vehicleModelCode: "ZD8"
            )
        )

        XCTAssertEqual(summary.validElapsedSeconds, 200.0, accuracy: 1e-6)
        XCTAssertEqual(summary.completedBatchCount, 20)
        XCTAssertEqual(summary.averageRoundDurationSeconds ?? -1, 10.0, accuracy: 1e-6)
        XCTAssertEqual(summary.effectiveStandardHighRateHz ?? -1, 0.1, accuracy: 1e-6)
        XCTAssertTrue(summary.hasExtendedHeaderPID)
        XCTAssertEqual(summary.activePIDCount, 2)
        XCTAssertEqual(summary.highFrequencyPIDCount, 2)
        XCTAssertTrue(summary.isRateDegradedOrHighLoad)
        XCTAssertTrue(summary.isEstimatedFromRawLogs)
    }

    /// 4条件ガードが1つでも未達の場合に `isRateDegradedOrHighLoad == false` となることを検証します。
    ///
    /// 責務: 180秒未満、10周回未満、レート/周回時間正常、高負荷寄与なしの単独未達で誤報を出さないことを確認します。
    func testFourConditionGuardUnmetReturnsFalseDegradedFlag() throws {
        // 条件1未達: 179.0秒 (< 180.0s), 10周回, 拡張PIDあり
        let shortElapsed = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: makeTwoPIDExtendedRounds(rounds: 10, roundNanos: 17_900_000_000)
            )
        )
        XCTAssertEqual(shortElapsed.validElapsedSeconds, 179.0, accuracy: 1e-6)
        XCTAssertEqual(shortElapsed.completedBatchCount, 10)
        XCTAssertTrue(shortElapsed.hasExtendedHeaderPID)
        XCTAssertFalse(shortElapsed.isRateDegradedOrHighLoad)

        // 条件2未達: 180.0秒, 9周回 (< 10), 拡張PIDあり
        let fewRounds = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: makeTwoPIDExtendedRounds(rounds: 9, roundNanos: 20_000_000_000)
            )
        )
        XCTAssertEqual(fewRounds.validElapsedSeconds, 180.0, accuracy: 1e-6)
        XCTAssertEqual(fewRounds.completedBatchCount, 9)
        XCTAssertFalse(fewRounds.isRateDegradedOrHighLoad)

        // 条件3未達: 180.0秒, 180周回 (1.0 Hz >= 1.0 && 1.0s < 1.5s), 拡張PIDあり
        let normalRate = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: makeTwoPIDExtendedRounds(rounds: 180, roundNanos: 1_000_000_000)
            )
        )
        XCTAssertEqual(normalRate.effectiveStandardHighRateHz ?? -1, 1.0, accuracy: 1e-6)
        XCTAssertEqual(normalRate.averageRoundDurationSeconds ?? -1, 1.0, accuracy: 1e-6)
        XCTAssertFalse(normalRate.isRateDegradedOrHighLoad)

        // 条件4未達: 180秒以上・10周回以上だが拡張ヘッダーなし・PID 1件・高頻度 1件
        let entries = (0..<10).map { idx in
            monotonicEntry(
                seq: Int64(idx),
                segment: 0,
                monoNanos: UInt64(idx) * 20_000_000_000,
                batchElapsedNanos: 20_000_000_000,
                service: 0x01,
                pid: 0x0C
            )
        }
        let summary = try XCTUnwrap(ConnectionSessionRawLogLoadSummaryEstimator.estimate(entries: entries))
        XCTAssertEqual(summary.validElapsedSeconds, 200.0, accuracy: 1e-6)
        XCTAssertEqual(summary.completedBatchCount, 10)
        XCTAssertFalse(summary.hasExtendedHeaderPID)
        XCTAssertEqual(summary.activePIDCount, 1)
        XCTAssertEqual(summary.highFrequencyPIDCount, 1)
        XCTAssertFalse(summary.isRateDegradedOrHighLoad)
        XCTAssertTrue(summary.isEstimatedFromRawLogs)
    }

    /// `Accumulator.append` を複数ページへ分割しても一括推定と完全一致することを検証します。
    ///
    /// 責務: ページ境界がセグメント途中・重複周回境界・レガシー混在・未整列入力を跨いでも結果が不変であることを確認します。
    func testAccumulatorPagingMatchesBatchEstimateAcrossSegmentAndRoundBoundaries() throws {
        let entries = [
            monotonicEntry(seq: 5, segment: 1, monoNanos: 20_000_000_000, batchElapsedNanos: 500_000_000, service: 0x01, pid: 0x0D),
            monotonicEntry(seq: 1, segment: 0, monoNanos: 1_000_000_000, batchElapsedNanos: 200_000_000, service: 0x01, pid: 0x0C),
            monotonicEntry(seq: 3, segment: 0, monoNanos: 3_000_000_000, batchElapsedNanos: 200_000_000, service: 0x01, pid: 0x0C),
            monotonicEntry(seq: 2, segment: 0, monoNanos: 2_000_000_000, batchElapsedNanos: 200_000_000, service: 0x01, pid: 0x0D),
            monotonicEntry(seq: 4, segment: 1, monoNanos: 18_000_000_000, batchElapsedNanos: 500_000_000, service: 0x01, pid: 0x0C),
            legacyEntry(seq: 6, offsetSeconds: 50.0, service: 0x01, pid: 0x0C),
            legacyEntry(seq: 7, offsetSeconds: 55.0, service: 0x01, pid: 0x0D)
        ]

        let batchResult = try XCTUnwrap(ConnectionSessionRawLogLoadSummaryEstimator.estimate(entries: entries))
        XCTAssertEqual(batchResult.validElapsedSeconds, 9.7, accuracy: 1e-6)
        XCTAssertEqual(batchResult.completedBatchCount, 4)
        XCTAssertEqual(batchResult.averageRoundDurationSeconds ?? -1, 2.425, accuracy: 1e-6)
        XCTAssertEqual(batchResult.effectiveStandardHighRateHz ?? -1, 4.0 / 9.7, accuracy: 1e-6)
        XCTAssertFalse(batchResult.hasExtendedHeaderPID)
        XCTAssertEqual(batchResult.activePIDCount, 2)
        XCTAssertEqual(batchResult.highFrequencyPIDCount, 2)
        XCTAssertFalse(batchResult.isRateDegradedOrHighLoad)
        XCTAssertTrue(batchResult.isEstimatedFromRawLogs)

        let sorted = entries.sorted { $0.sequence < $1.sequence }

        for pageSize in [1, 2, 3, 4] {
            var accumulator = ConnectionSessionRawLogLoadSummaryEstimator.Accumulator()
            accumulator.append([])
            var offset = 0
            while offset < sorted.count {
                let end = min(offset + pageSize, sorted.count)
                accumulator.append(Array(sorted[offset..<end]))
                offset = end
            }
            let pagedResult = try XCTUnwrap(accumulator.finalize())
            XCTAssertEqual(pagedResult, batchResult, "pageSize: \(pageSize)")
        }
    }

    /// `finalize()` 時の残存フラッシュ・単一エントリ・異常な `monotonicNanoseconds` 逆行でも安全に算出することを検証します。
    ///
    /// 責務: 単一エントリで先頭バッチ経過時間が加算されること、およびセグメント内の単調時刻逆転で `UInt64` アンダーフローしないことを確認します。
    func testSingleEntryFinalizeAndDecreasingMonotonicOrderSafety() throws {
        let single = [
            monotonicEntry(
                seq: 0,
                segment: 0,
                monoNanos: 5_000_000_000,
                batchElapsedNanos: 2_500_000_000,
                service: 0x01,
                pid: 0x0C
            )
        ]
        let singleSummary = try XCTUnwrap(ConnectionSessionRawLogLoadSummaryEstimator.estimate(entries: single))
        XCTAssertEqual(singleSummary.validElapsedSeconds, 2.5, accuracy: 1e-9)
        XCTAssertEqual(singleSummary.completedBatchCount, 1)
        XCTAssertEqual(singleSummary.averageRoundDurationSeconds ?? -1, 2.5, accuracy: 1e-9)
        XCTAssertEqual(singleSummary.effectiveStandardHighRateHz ?? -1, 0.4, accuracy: 1e-9)

        // 同一セグメント内で後の sequence に小さい monotonicNanoseconds が来ても min/max により非負のまま処理される
        let reversedMono = [
            monotonicEntry(seq: 0, segment: 0, monoNanos: 8_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0C),
            monotonicEntry(seq: 1, segment: 0, monoNanos: 3_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0D)
        ]
        let reversedSummary = try XCTUnwrap(ConnectionSessionRawLogLoadSummaryEstimator.estimate(entries: reversedMono))
        XCTAssertEqual(reversedSummary.validElapsedSeconds, 6.0, accuracy: 1e-9)
        XCTAssertEqual(reversedSummary.completedBatchCount, 1)
    }

    /// レガシーログの `observedAt` ギャップ分割（>30s・逆行）および30秒境界の非分割を検証します。
    ///
    /// 責務: 30秒ちょうどは同一クラスタ、30秒超および時刻逆行は別クラスタへ分割されギャップ時間が除外されることを確認します。
    func testLegacyGapSplittingAndMonotonicLegacyMixedTransition() throws {
        let entries = [
            // クラスタ1: 0s -> 30s (境界値 30.0s は分割されない) => 経過30s, 1周回
            legacyEntry(seq: 0, offsetSeconds: 0.0, service: 0x01, pid: 0x05),
            legacyEntry(seq: 1, offsetSeconds: 30.0, service: 0x01, pid: 0x0B),
            // クラスタ2: 60.1s (+30.1s > 30.0s で分割) -> 70.1s => 経過10s, 1周回
            legacyEntry(seq: 2, offsetSeconds: 60.1, service: 0x01, pid: 0x05),
            legacyEntry(seq: 3, offsetSeconds: 70.1, service: 0x01, pid: 0x0B),
            // クラスタ3: 65.0s (時刻逆行 < 0 で分割) -> 69.0s => 経過4s, 1周回
            legacyEntry(seq: 4, offsetSeconds: 65.0, service: 0x01, pid: 0x05),
            legacyEntry(seq: 5, offsetSeconds: 69.0, service: 0x01, pid: 0x0B),
            // モノトニックセグメントへ遷移 (レガシークラスタ3がフラッシュされる): 経過 2s (1s span + 1s firstElapsed), 1周回
            monotonicEntry(seq: 6, segment: 0, monoNanos: 1_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x05),
            monotonicEntry(seq: 7, segment: 0, monoNanos: 2_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0B),
            // 再びレガシーへ遷移 (モノトニックがフラッシュされる): 100s -> 105s => 経過5s, 1周回
            legacyEntry(seq: 8, offsetSeconds: 100.0, service: 0x01, pid: 0x05),
            legacyEntry(seq: 9, offsetSeconds: 105.0, service: 0x01, pid: 0x0B)
        ]

        // 非高頻度PID (0x05, 0x0B) のみ -> effectiveStandardHighRateHz == nil
        let summary = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: entries,
                legacyGapThresholdSeconds: 30.0
            )
        )

        XCTAssertEqual(summary.validElapsedSeconds, 51.0, accuracy: 1e-6)
        XCTAssertEqual(summary.completedBatchCount, 5)
        XCTAssertNil(summary.effectiveStandardHighRateHz)
        XCTAssertEqual(summary.highFrequencyPIDCount, 0)
        XCTAssertEqual(summary.activePIDCount, 2)

        // 負・NaNのしきい値でもクラッシュせず安全動作する
        let negThreshold = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: [legacyEntry(seq: 0, offsetSeconds: 0, service: 0x01, pid: 0x0C), legacyEntry(seq: 1, offsetSeconds: 1, service: 0x01, pid: 0x0D)],
                legacyGapThresholdSeconds: -5.0
            )
        )
        XCTAssertEqual(negThreshold.completedBatchCount, 2)
        XCTAssertEqual(negThreshold.validElapsedSeconds, 0.0, accuracy: 1e-9)

        let nanThreshold = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: [legacyEntry(seq: 0, offsetSeconds: 0, service: 0x01, pid: 0x0C), legacyEntry(seq: 1, offsetSeconds: 10, service: 0x01, pid: 0x0D)],
                legacyGapThresholdSeconds: .nan
            )
        )
        XCTAssertEqual(nanThreshold.completedBatchCount, 1)
        XCTAssertEqual(nanThreshold.validElapsedSeconds, 10.0, accuracy: 1e-9)
    }

    /// 定義引当て順（型式一致→非廃止→revision降順→標準4件フォールバック）と辞書オーバーロードを検証します。
    ///
    /// 責務: 廃止定義の除外、車種一致定義の標準定義に対する優先、高リビジョン優先、標準4件フォールバックを確認します。
    func testDefinitionResolutionPriorityAndStandardFourFallback() throws {
        let entries = [
            monotonicEntry(seq: 0, segment: 0, monoNanos: 1_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x05),
            monotonicEntry(seq: 1, segment: 0, monoNanos: 2_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x22, pid: 0x2001, header: 0x7E0),
            monotonicEntry(seq: 2, segment: 0, monoNanos: 3_000_000_000, batchElapsedNanos: 1_000_000_000, service: 0x01, pid: 0x0C)
        ]

        // 0x01/0x05: 標準 rev1 (.low), 車種ZD8 rev1 (.high), 車種ZD8 rev2 (.normal), 車種ZD8 rev3 (.high, isDeprecated: true), 別車種ZC6 rev5 (.high)
        // -> 車種ZD8 rev2 (.normal) が採用されるべき
        // 0x22/0x2001: 標準 rev1 (.normal), 車種ZD8 rev2 (.high) -> 車種ZD8 rev2 (.high) が採用されるべき
        // 0x01/0x0C: 定義なし -> 標準4件フォールバックにより .high 扱い
        let definitions = [
            makeDefinition(service: 0x01, pid: 0x05, vehicleModelCode: nil, pollingTier: .low, revision: 10),
            makeDefinition(service: 0x01, pid: 0x05, vehicleModelCode: "ZD8", pollingTier: .high, revision: 1),
            makeDefinition(service: 0x01, pid: 0x05, vehicleModelCode: " zd8 ", pollingTier: .normal, revision: 2),
            makeDefinition(service: 0x01, pid: 0x05, vehicleModelCode: "ZD8", pollingTier: .high, isDeprecated: true, revision: 3),
            makeDefinition(service: 0x01, pid: 0x05, vehicleModelCode: "ZC6", pollingTier: .high, revision: 5),
            makeDefinition(service: 0x22, pid: 0x2001, header: 0x7E0, vehicleModelCode: nil, pollingTier: .normal, revision: 9),
            makeDefinition(service: 0x22, pid: 0x2001, header: 0x7E0, vehicleModelCode: "ZD8", pollingTier: .high, revision: 2)
        ]

        let zd8Summary = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: entries,
                definitions: definitions,
                vehicleModelCode: "ZD8"
            )
        )
        XCTAssertEqual(zd8Summary.highFrequencyPIDCount, 2) // 0x22/0x2001 (.high) + 0x01/0x0C (fallback)
        XCTAssertNotNil(zd8Summary.effectiveStandardHighRateHz)

        // vehicleModelCode == nil のときは標準定義のみ適用 (0x01/0x05 は .low, 0x22/0x2001 は .normal, 0x01/0x0C のみ fallback .high)
        let nilModelSummary = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: entries,
                definitions: definitions,
                vehicleModelCode: nil
            )
        )
        XCTAssertEqual(nilModelSummary.highFrequencyPIDCount, 1)

        // 辞書オーバーロードでも同等に判定される
        let dict: [OBDPIDRequest: OBDPIDDefinition] = [
            OBDPIDRequest(service: 0x22, pid: 0x2001, header: 0x7E0): makeDefinition(
                service: 0x22,
                pid: 0x2001,
                header: 0x7E0,
                vehicleModelCode: "ZD8",
                pollingTier: .high,
                revision: 2
            )
        ]
        let dictSummary = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: entries,
                definitions: dict
            )
        )
        XCTAssertEqual(dictSummary.highFrequencyPIDCount, 2)
        XCTAssertTrue(dictSummary.isEstimatedFromRawLogs)
    }

    /// 空ログや0周回状態では `nil` を返し、`0` 埋めしたサマリーを返さないことを検証します。
    ///
    /// 責務: Rawログが空のセッションを `0 Hz` や `0 batches` として誤記録しないことを確認します。
    func testEmptyLogsReturnNilWithoutZeroPadding() {
        XCTAssertNil(ConnectionSessionRawLogLoadSummaryEstimator.estimate(entries: []))
        XCTAssertNil(ConnectionSessionRawLogLoadSummaryEstimator.estimate(entries: [], definitions: [:]))
        var emptyAcc = ConnectionSessionRawLogLoadSummaryEstimator.Accumulator()
        emptyAcc.append([])
        XCTAssertNil(emptyAcc.finalize())
        XCTAssertNil(emptyAcc.finalize(definitions: [:]))
    }

    /// 片側 `nil` の単調情報がレガシー経路へフォールバックし、`.infinity` しきい値が30秒へ正規化されることを検証します。
    ///
    /// 責務: `monotonicNanoseconds` と `segmentOrdinal` の片方のみ非 `nil` ならレガシー分割となり、`.infinity` が30秒分割となることを確認します。
    func testPartialMonotonicMetadataFallsBackToLegacyAndInfinityThresholdNormalizes() throws {
        XCTAssertEqual(
            ConnectionSessionRawLogLoadSummaryEstimator.Accumulator(legacyGapThresholdSeconds: .infinity).legacyGapThresholdSeconds,
            30.0,
            accuracy: 1e-9
        )

        let entries = [
            partialMonotonicEntry(seq: 0, offsetSeconds: 0.0, monoNanos: 1_000_000_000, segment: nil, pid: 0x0C),
            partialMonotonicEntry(seq: 1, offsetSeconds: 10.0, monoNanos: nil, segment: 0, pid: 0x0D),
            partialMonotonicEntry(seq: 2, offsetSeconds: 50.0, monoNanos: 99_000_000_000, segment: nil, pid: 0x0C),
            partialMonotonicEntry(seq: 3, offsetSeconds: 55.0, monoNanos: nil, segment: 1, pid: 0x0D)
        ]
        let summary = try XCTUnwrap(
            ConnectionSessionRawLogLoadSummaryEstimator.estimate(
                entries: entries,
                legacyGapThresholdSeconds: .infinity
            )
        )
        XCTAssertEqual(summary.validElapsedSeconds, 15.0, accuracy: 1e-6)
        XCTAssertEqual(summary.completedBatchCount, 2)
        XCTAssertEqual(summary.activePIDCount, 2)
        XCTAssertEqual(summary.highFrequencyPIDCount, 2)
        XCTAssertTrue(summary.isEstimatedFromRawLogs)
    }

    /// 拡張PIDを含む2PID周回のモノトニックRawログ配列を生成します。
    ///
    /// 責務: 4条件ガードの各境界を検証するための標準＋拡張PID周回列を組み立てます。
    private func makeTwoPIDExtendedRounds(rounds: Int, roundNanos: UInt64) -> [ConnectionSessionRawLogEntry] {
        (0..<rounds).flatMap { round in
            let monoBase = UInt64(round) * roundNanos
            let half = roundNanos / 2
            return [
                monotonicEntry(seq: Int64(round * 2), segment: 0, monoNanos: monoBase, batchElapsedNanos: half, service: 0x01, pid: 0x0C),
                monotonicEntry(
                    seq: Int64(round * 2 + 1),
                    segment: 0,
                    monoNanos: monoBase + half,
                    batchElapsedNanos: half,
                    service: 0x22,
                    pid: 0x1001,
                    header: 0x7E0
                )
            ]
        }
    }

    /// `monotonicNanoseconds` または `segmentOrdinal` の片側のみ設定したテスト用エントリを生成します。
    ///
    /// 責務: レガシーフォールバック境界検証用の部分モノトニックエントリを組み立てます。
    private func partialMonotonicEntry(
        seq: Int64,
        offsetSeconds: TimeInterval,
        monoNanos: UInt64?,
        segment: Int?,
        pid: UInt16
    ) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            batchElapsedNanoseconds: 100_000,
            service: 0x01,
            pid: pid,
            header: nil,
            payload: [0x01],
            monotonicNanoseconds: monoNanos,
            segmentOrdinal: segment
        )
    }

    /// モノトニック時刻とセグメント番号付きのRawログエントリを生成します。
    ///
    /// 責務: 単調経過時間および連続取得区間の挙動を再現するテスト用Rawエントリを組み立てます。
    private func monotonicEntry(
        seq: Int64,
        segment: Int,
        monoNanos: UInt64,
        batchElapsedNanos: UInt64,
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil
    ) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(TimeInterval(seq)),
            batchElapsedNanoseconds: batchElapsedNanos,
            service: service,
            pid: pid,
            header: header,
            payload: [0x01],
            monotonicNanoseconds: monoNanos,
            segmentOrdinal: segment
        )
    }

    /// モノトニック時刻を持たないレガシーRawログエントリを生成します。
    ///
    /// 責務: 観測時刻クラスタリングおよびギャップ分割のテスト用レガシーRawエントリを組み立てます。
    private func legacyEntry(
        seq: Int64,
        offsetSeconds: TimeInterval,
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil
    ) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            batchElapsedNanoseconds: 100_000,
            service: service,
            pid: pid,
            header: header,
            payload: [0x01],
            monotonicNanoseconds: nil,
            segmentOrdinal: nil
        )
    }

    /// テスト用のOBD PID定義を生成します。
    ///
    /// 責務: 車両型式・ポーリング階層・廃止フラグ・リビジョンを指定したPID定義を組み立てます。
    private func makeDefinition(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        vehicleModelCode: String?,
        pollingTier: OBDPIDPollingTier,
        isDeprecated: Bool = false,
        revision: Int
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            vehicleModelCode: vehicleModelCode,
            nameKey: "pid.\(service).\(pid)",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: 0,
            maximumValue: 255,
            pollingTier: pollingTier,
            isDeprecated: isDeprecated,
            sourceURI: "https://example.com/obd",
            revision: revision
        )
    }
}
