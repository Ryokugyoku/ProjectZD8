import Foundation
import XCTest
@testable import ZD8Domain

/// `AnalysisTelemetrySeries` の時系列索引・後方互換・適応ギャップ評価・異密度結合・`originKind` ガードを検証します。
final class AnalysisTelemetrySeriesTests: XCTestCase {
    private let baseDate = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let sparsePID = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
    private let densePID = OBDPIDRequest(service: 0x01, pid: 0x0C)
    private let auxPID = OBDPIDRequest(service: 0x01, pid: 0x0D)

    /// 初期化時の不正値除外・定義値域境界・時刻および連番による決定論的整列を検証します。
    ///
    /// 責務: 未デコード・非有限・範囲外サンプルが除外され、境界値のみが昇順保持されることを確認します。
    func testInitFiltersInvalidSamplesAndSortsDeterministically() {
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(seq: 5, offset: 2.0, request: densePID, value: 3000, min: 0, max: 8000),
            makeSample(seq: 2, offset: 1.0, request: densePID, value: 1500, min: 0, max: 8000),
            makeSample(seq: 1, offset: 1.0, request: densePID, value: 0, min: 0, max: 8000),
            makeSample(seq: 3, offset: 1.5, request: densePID, value: 8000, min: 0, max: 8000),
            makeSample(seq: 4, offset: 1.6, request: densePID, value: nil),
            makeSample(seq: 6, offset: 1.7, request: densePID, value: .nan),
            makeSample(seq: 7, offset: 1.8, request: densePID, value: .infinity),
            makeSample(seq: 8, offset: 1.9, request: densePID, value: 2000, isDecodable: false),
            makeSample(seq: 9, offset: 2.1, request: densePID, value: -1, min: 0, max: 8000),
            makeSample(seq: 10, offset: 2.2, request: densePID, value: 8001, min: 0, max: 8000)
        ]

        let series = AnalysisTelemetrySeries(samples: samples)
        XCTAssertEqual(series.values(for: densePID), [0.0, 1500.0, 8000.0, 3000.0])
        XCTAssertEqual(series.samples(for: densePID).map(\.sequence), [1, 2, 3, 5])
        XCTAssertEqual(series.samples(for: sparsePID), [])
    }

    /// `nearestValue`・`nearestAverageValue`・平均/標本標準偏差ヘルパーを検証します。
    ///
    /// 責務: 二分探索による許容窓境界、複数 PID 平均、および統計関数の 2 件未満防御を確認します。
    func testNearestValueAverageAndStatisticsHelpers() {
        let series = AnalysisTelemetrySeries(samples: [
            makeSample(seq: 1, offset: 0.0, request: densePID, value: 1000),
            makeSample(seq: 2, offset: 2.0, request: densePID, value: 2000),
            makeSample(seq: 3, offset: 0.1, request: auxPID, value: 40)
        ])

        XCTAssertNil(series.nearestValue(for: sparsePID, around: baseDate, maxGap: 3.0))
        XCTAssertEqual(series.nearestValue(for: densePID, around: baseDate.addingTimeInterval(1.0), maxGap: 1.0) ?? -1, 1000, accuracy: 1e-9)
        XCTAssertEqual(series.nearestValue(for: densePID, around: baseDate.addingTimeInterval(5.0), maxGap: 3.0) ?? -1, 2000, accuracy: 1e-9)
        XCTAssertNil(series.nearestValue(for: densePID, around: baseDate.addingTimeInterval(5.01), maxGap: 3.0))
        XCTAssertEqual(series.nearestAverageValue(for: [densePID, auxPID], around: baseDate, maxGap: 0.5) ?? -1, 520, accuracy: 1e-9)
        XCTAssertNil(series.nearestAverageValue(for: [sparsePID], around: baseDate, maxGap: 3.0))

        XCTAssertNil(AnalysisTelemetrySeries.mean(of: []))
        XCTAssertNil(AnalysisTelemetrySeries.mean(of: [.infinity]))
        XCTAssertEqual(AnalysisTelemetrySeries.mean(of: [10.0, 20.0]) ?? -1, 15.0, accuracy: 1e-9)
        XCTAssertNil(AnalysisTelemetrySeries.sampleStandardDeviation(of: [10.0]))
        XCTAssertEqual(AnalysisTelemetrySeries.sampleStandardDeviation(of: [10.0, 14.0]) ?? -1, sqrt(8.0), accuracy: 1e-9)
    }

    /// 既存 `reliableDurations(for:)` の後方互換（中央間隔 3 倍・[1, 10] 秒クランプ）を検証します。
    ///
    /// 責務: 既存シグネチャが 41 秒間隔を旧上限 10 秒超で 0 秒除外する従来仕様を維持していることを確認します。
    func testLegacyReliableDurationsBackwardCompatibility() {
        let single = AnalysisTelemetrySeries.reliableDurations(for: [makeSample(seq: 1, offset: 0.0, request: densePID, value: 1000)])
        XCTAssertEqual(single, [0.0])

        let equal = AnalysisTelemetrySeries.reliableDurations(for: [
            makeSample(seq: 1, offset: 0.0, request: densePID, value: 1000),
            makeSample(seq: 2, offset: 0.0, request: densePID, value: 1100)
        ])
        XCTAssertEqual(equal, [0.0, 0.0])

        // ギャップ: [1, 1, 1, 3.0, 3.001, -1.0] -> 正間隔 5 件の median=1.0 -> maxGap=3.0
        let points = [0.0, 1.0, 2.0, 3.0, 6.0, 9.001, 8.001].enumerated().map { idx, t in
            makeSample(seq: Int64(idx + 1), offset: t, request: densePID, value: 1000)
        }
        let durations = AnalysisTelemetrySeries.reliableDurations(for: points)
        XCTAssertEqual(durations, [1.0, 1.0, 1.0, 3.0, 0.0, 0.0, 0.0])

        let slow41 = [0.0, 41.0, 82.0].enumerated().map { idx, t in
            makeSample(seq: Int64(idx + 1), offset: t, request: sparsePID, value: 90)
        }
        XCTAssertEqual(AnalysisTelemetrySeries.reliableDurations(for: slow41), [0.0, 0.0, 0.0])
    }

    /// 適応版 `reliableDurations(for:profile:)` と `gapEvaluation(for:profile:)` の不正時刻除外と配列長維持を検証します。
    ///
    /// 責務: 不正値・NaN・Inf の時刻を統計から除外しつつ、返却配列長を元入力長と一致させ不正位置を 0.0 秒にすることを確認します。
    func testAdaptiveGapEvaluationAndReliableDurationsFilterInvalidSamples() {
        let points: [SessionTelemetrySampleInput] = [
            makeSample(seq: 1, offset: 0.0, request: sparsePID, value: 95, min: 0, max: 160),
            makeSample(seq: 2, offset: 1.0, request: sparsePID, value: .nan, min: 0, max: 160),
            makeSample(seq: 3, offset: 2.0, request: sparsePID, value: .infinity, min: 0, max: 160),
            makeSample(seq: 4, offset: 3.0, request: sparsePID, value: 200, min: 0, max: 160),
            makeSample(seq: 5, offset: 4.0, request: sparsePID, value: 100, isDecodable: false),
            makeSample(seq: 6, offset: 41.0, request: sparsePID, value: 102, min: 0, max: 160),
            makeSample(seq: 7, offset: 82.0, request: sparsePID, value: 105, min: 0, max: 160),
            makeSample(seq: 8, offset: 382.0, request: sparsePID, value: 110, min: 0, max: 160)
        ]

        let staticEval = AnalysisTelemetrySeries.gapEvaluation(for: points, profile: .slowThermalOrState)
        XCTAssertEqual(staticEval.medianGapSeconds ?? -1, 41.0, accuracy: 1e-9)
        XCTAssertEqual(staticEval.p95GapSeconds ?? -1, 300.0, accuracy: 1e-9)
        XCTAssertEqual(staticEval.maxGapSeconds, 90.0, accuracy: 1e-9)

        let series = AnalysisTelemetrySeries(samples: points)
        XCTAssertEqual(series.gapEvaluation(for: sparsePID, profile: .slowThermalOrState), staticEval)

        let durations = AnalysisTelemetrySeries.reliableDurations(for: points, profile: .slowThermalOrState)
        XCTAssertEqual(durations.count, points.count)
        XCTAssertEqual(durations, [41.0, 0.0, 0.0, 0.0, 0.0, 41.0, 0.0, 0.0])

        let oneValidOnly = AnalysisTelemetrySeries.reliableDurations(
            for: Array(points.prefix(3)),
            profile: .slowThermalOrState
        )
        XCTAssertEqual(oneValidOnly, [0.0, 0.0, 0.0])
    }

    /// インスタンス版 `joinPairs` の疎密 0 件・許容窓境界・p95 拡大と上限 4.5 秒クランプを検証します。
    ///
    /// 責務: 疎・密欠損時の空配列返却と `toleranceSeconds` 解決、許容窓内外の結合判定を確認します。
    func testJoinPairsInstanceMethodBoundariesAndEmptyInputs() {
        let sparseOnly = AnalysisTelemetrySeries(samples: [
            makeSample(seq: 1, offset: 0.0, request: sparsePID, value: 90)
        ])
        let emptyDenseRes = sparseOnly.joinPairs(sparseMetric: sparsePID, denseMetric: densePID)
        XCTAssertEqual(emptyDenseRes.pairs, [])
        XCTAssertEqual(emptyDenseRes.toleranceSeconds, 2.5, accuracy: 1e-9)

        let denseOnly = AnalysisTelemetrySeries(samples: [
            makeSample(seq: 1, offset: 0.0, request: densePID, value: 2000),
            makeSample(seq: 2, offset: 3.0, request: densePID, value: 2500)
        ])
        let emptySparseRes = denseOnly.joinPairs(sparseMetric: sparsePID, denseMetric: densePID)
        XCTAssertEqual(emptySparseRes.pairs, [])
        XCTAssertEqual(emptySparseRes.toleranceSeconds, 3.6, accuracy: 1e-9)

        // 既定窓 2.5 秒境界（dense p95 = 2.0 <= 2.5）
        let boundarySeries = AnalysisTelemetrySeries(samples: [
            makeSample(seq: 1, offset: 0.0, request: densePID, value: 1000),
            makeSample(seq: 2, offset: 2.0, request: densePID, value: 2000),
            makeSample(seq: 3, offset: 4.5, request: sparsePID, value: 95),
            makeSample(seq: 4, offset: 4.501, request: sparsePID, value: 96)
        ])
        let boundaryJoin = boundarySeries.joinPairs(sparseMetric: sparsePID, denseMetric: densePID)
        XCTAssertEqual(boundaryJoin.toleranceSeconds, 2.5, accuracy: 1e-9)
        XCTAssertEqual(boundaryJoin.pairs, [
            AnalysisTelemetrySeries.JoinedSamplePair(
                observedAt: baseDate.addingTimeInterval(4.5),
                sparseValue: 95,
                denseValue: 2000
            )
        ])

        // dense p95 = 5.0 秒 -> 5.0 * 1.2 = 6.0 -> 上限 4.5 秒クランプ
        let expandedSeries = AnalysisTelemetrySeries(samples: [
            makeSample(seq: 1, offset: 0.0, request: densePID, value: 1500),
            makeSample(seq: 2, offset: 5.0, request: densePID, value: 2500),
            makeSample(seq: 3, offset: 9.5, request: sparsePID, value: 100),
            makeSample(seq: 4, offset: 9.6, request: sparsePID, value: 101)
        ])
        let expandedJoin = expandedSeries.joinPairs(sparseMetric: sparsePID, denseMetric: densePID)
        XCTAssertEqual(expandedJoin.toleranceSeconds, 4.5, accuracy: 1e-9)
        XCTAssertEqual(expandedJoin.pairs.count, 1)
        XCTAssertEqual(expandedJoin.pairs.first?.sparseValue ?? -1, 100, accuracy: 1e-9)
        XCTAssertEqual(expandedJoin.pairs.first?.denseValue ?? -1, 2500, accuracy: 1e-9)
    }

    /// 静的 `joinPairs(sparseSamples:denseSamples:)` の未整列・無効値除外・結合結果を検証します。
    ///
    /// 責務: 任意抽出配列でも不正値除外と時系列整列を行った上で最近傍結合と許容窓を返すことを確認します。
    func testJoinPairsStaticMethodFiltersAndSorts() {
        let sparseSamples = [
            makeSample(seq: 2, offset: 10.0, request: sparsePID, value: 98),
            makeSample(seq: 1, offset: 0.2, request: sparsePID, value: 90),
            makeSample(seq: 3, offset: 0.3, request: sparsePID, value: .nan)
        ]
        let denseSamples = [
            makeSample(seq: 2, offset: 3.0, request: densePID, value: 2200),
            makeSample(seq: 1, offset: 0.0, request: densePID, value: 1800),
            makeSample(seq: 3, offset: 10.1, request: densePID, value: 3000, isDecodable: false)
        ]

        let result = AnalysisTelemetrySeries.joinPairs(
            sparseSamples: sparseSamples,
            denseSamples: denseSamples
        )
        XCTAssertEqual(result.toleranceSeconds, 3.6, accuracy: 1e-9)
        XCTAssertEqual(result.pairs, [
            AnalysisTelemetrySeries.JoinedSamplePair(
                observedAt: baseDate.addingTimeInterval(0.2),
                sparseValue: 90,
                denseValue: 1800
            )
        ])

        let emptyStatic = AnalysisTelemetrySeries.joinPairs(sparseSamples: [], denseSamples: denseSamples)
        XCTAssertEqual(emptyStatic.pairs, [])
        XCTAssertEqual(emptyStatic.toleranceSeconds, 3.6, accuracy: 1e-9)
    }

    /// セッション単位 `joinPairs(sparseSessions:denseSessions:)` のセッション跨ぎ誤結合防止と許容窓非汚染を検証します。
    ///
    /// 責務: セッション間大空白で許容窓が拡大せず、近接時刻でも別セッション同士が結合されないことを確認します。
    func testJoinPairsSessionsPreventsCrossSessionJoinAndGapPollution() {
        let emptyResult = AnalysisTelemetrySeries.joinPairs(sparseSessions: [], denseSessions: [])
        XCTAssertTrue(emptyResult.pairs.isEmpty)
        XCTAssertEqual(emptyResult.toleranceSeconds, 2.5, accuracy: 1e-9)

        // セッション1は dense のみ (t=0, 1, 2.0)、セッション2は t=2.5 に sparse・t=10800..10802 に dense/sparse
        let denseSession1 = [
            makeSample(seq: 1, offset: 0.0, request: densePID, value: 1_000),
            makeSample(seq: 2, offset: 1.0, request: densePID, value: 1_200),
            makeSample(seq: 3, offset: 2.0, request: densePID, value: 1_500)
        ]
        let sparseSession1: [SessionTelemetrySampleInput] = []
        let denseSession2 = [
            makeSample(seq: 4, offset: 10_800.0, request: densePID, value: 2_000),
            makeSample(seq: 5, offset: 10_801.0, request: densePID, value: 2_100),
            makeSample(seq: 6, offset: 10_802.0, request: densePID, value: 2_200)
        ]
        let sparseSession2 = [
            // セッション1末尾 (2.0) からは 0.5 秒差だがセッション2側なので結合不可
            makeSample(seq: 7, offset: 2.5, request: sparsePID, value: 88),
            makeSample(seq: 8, offset: 10_800.2, request: sparsePID, value: 94)
        ]

        let sessionJoin = AnalysisTelemetrySeries.joinPairs(
            sparseSessions: [sparseSession1, sparseSession2],
            denseSessions: [denseSession1, denseSession2]
        )
        XCTAssertEqual(sessionJoin.toleranceSeconds, 2.5, accuracy: 1e-9)
        XCTAssertEqual(sessionJoin.pairs, [
            AnalysisTelemetrySeries.JoinedSamplePair(
                observedAt: baseDate.addingTimeInterval(10_800.2),
                sparseValue: 94,
                denseValue: 2_000
            )
        ])

        // 複数セッション間の大空白が gapEvaluation(forSessions:) へ混入しないことも確認
        let evalSessions = AnalysisTelemetrySeries.gapEvaluation(
            forSessions: [denseSession1, denseSession2],
            profile: .highFrequencyControl
        )
        XCTAssertEqual(evalSessions.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(evalSessions.p95GapSeconds ?? -1, 1.0, accuracy: 1e-9)
    }

    /// `SessionTelemetrySampleInput` の既定 `originKind` 後方互換と検証済み公式/コミュニティ判定を検証します。
    ///
    /// 責務: `originKind` 省略時が `.officialAdmin` となり、`.localCustom` と `.experimental` が確実に除外されることを確認します。
    func testSessionTelemetrySampleInputOriginKindCompatibilityAndGuards() {
        let defaultInput = SessionTelemetrySampleInput(
            sequence: 1,
            observedAt: baseDate,
            request: sparsePID,
            value: 90.0
        )
        XCTAssertEqual(defaultInput.originKind, .officialAdmin)
        XCTAssertEqual(defaultInput.verificationStatus, .verified)
        XCTAssertTrue(defaultInput.isVerifiedOfficialOrCommunity)

        let communityVerified = makeSample(
            seq: 2, offset: 1.0, request: sparsePID, value: 92,
            verificationStatus: .verified, originKind: .communityApproved
        )
        XCTAssertTrue(communityVerified.isVerifiedOfficialOrCommunity)

        let localCustomVerified = makeSample(
            seq: 3, offset: 2.0, request: sparsePID, value: 94,
            verificationStatus: .verified, originKind: .localCustom
        )
        XCTAssertFalse(localCustomVerified.isVerifiedOfficialOrCommunity)

        let experimentalOfficial = makeSample(
            seq: 4, offset: 3.0, request: sparsePID, value: 96,
            verificationStatus: .experimental, originKind: .officialAdmin
        )
        XCTAssertFalse(experimentalOfficial.isVerifiedOfficialOrCommunity)

        let experimentalCommunity = makeSample(
            seq: 5, offset: 4.0, request: sparsePID, value: 98,
            verificationStatus: .experimental, originKind: .communityApproved
        )
        XCTAssertFalse(experimentalCommunity.isVerifiedOfficialOrCommunity)
    }

    private func makeSample(
        seq: Int64,
        offset: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
        min: Double? = nil,
        max: Double? = nil,
        isDecodable: Bool = true,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            request: request,
            value: value,
            minimumValue: min,
            maximumValue: max,
            verificationStatus: verificationStatus,
            isDecodable: isDecodable,
            originKind: originKind
        )
    }
}
