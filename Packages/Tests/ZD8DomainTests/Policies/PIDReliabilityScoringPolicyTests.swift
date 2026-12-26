import XCTest
@testable import ZD8Domain

/// `PIDReliabilityScoringPolicy` の閉形式信頼性スコア算出と MECE グレード判定を検証します。
final class PIDReliabilityScoringPolicyTests: XCTestCase {
    private let policy = PIDReliabilityScoringPolicy()
    private let targetDigest = "sha256:formula-v1"
    private let baseNow = Date(timeIntervalSince1970: 1_750_000_000)

    /// 空配列および空ターゲットダイジェスト時に `.insufficient` が返ることを検証します。
    ///
    /// 責務: 入力不足・不正ダイジェスト時に安全な初期スコア（`0.0` / `failureRate 1.0`）を返すことを確認します。
    func testEmptySignalsAndBlankTargetDigestReturnInsufficient() {
        let emptyResult = policy.evaluate(
            signals: [],
            targetFormulaDigest: targetDigest,
            referenceNow: baseNow
        )
        XCTAssertEqual(emptyResult.targetFormulaDigest, targetDigest)
        XCTAssertEqual(emptyResult.normalizedScore, 0.0, accuracy: 1e-9)
        XCTAssertEqual(emptyResult.failureRate, 1.0, accuracy: 1e-9)
        XCTAssertEqual(emptyResult.uniqueReporterCount, 0)
        XCTAssertEqual(emptyResult.referenceMeterVerifiedCount, 0)
        XCTAssertEqual(emptyResult.totalObservedSampleCount, 0)
        XCTAssertEqual(emptyResult.grade, .insufficient)
        XCTAssertFalse(emptyResult.meetsPromotionGrade)
        XCTAssertEqual(emptyResult.evaluatedAt, baseNow)

        let validSignal = makeSignal(reporter: "r1", outcome: .successValid, samples: 10)
        let blankTargetResult = policy.evaluate(
            signals: [validSignal],
            targetFormulaDigest: "   \n ",
            referenceNow: baseNow
        )
        XCTAssertEqual(blankTargetResult.uniqueReporterCount, 0)
        XCTAssertEqual(blankTargetResult.grade, .insufficient)
    }

    /// 数式ダイジェスト不一致・空指紋・日時ウィンドウ外（C-5）の報告が除外されることを検証します。
    ///
    /// 責務: `reportedAt == now + 86_400` 許容、`> now + 86_400` 除外、365日境界、ダイジェスト不一致除外を確認します。
    func testFiltersMismatchedDigestBlankReporterAndTimeWindowBoundaries() {
        let maxFuture = baseNow.addingTimeInterval(PIDReliabilityScoringPolicy.futureSkewToleranceSeconds)
        let overFuture = baseNow.addingTimeInterval(PIDReliabilityScoringPolicy.futureSkewToleranceSeconds + 1)
        let minPast = baseNow.addingTimeInterval(-PIDReliabilityScoringPolicy.maxLookbackWindowSeconds)
        let overPast = baseNow.addingTimeInterval(-PIDReliabilityScoringPolicy.maxLookbackWindowSeconds - 1)

        let signals: [PIDReliabilitySignal] = [
            makeSignal(reporter: "r-future-ok", outcome: .successValid, ref: true, samples: 10, reportedAt: maxFuture),
            makeSignal(reporter: "r-past-ok", outcome: .successValid, ref: false, samples: 10, reportedAt: minPast),
            makeSignal(reporter: "r-now-ok", outcome: .successValid, ref: false, samples: 10, reportedAt: baseNow),
            makeSignal(reporter: "r-future-out", outcome: .negativeResponse, samples: 10, reportedAt: overFuture),
            makeSignal(reporter: "r-past-out", outcome: .negativeResponse, samples: 10, reportedAt: overPast),
            makeSignal(reporter: "r-wrong-digest", outcome: .negativeResponse, samples: 10, digest: "sha256:other"),
            makeSignal(reporter: "   ", outcome: .negativeResponse, samples: 10)
        ]

        let result = policy.evaluate(signals: signals, targetFormulaDigest: targetDigest, referenceNow: baseNow)
        XCTAssertEqual(result.uniqueReporterCount, 3)
        XCTAssertEqual(result.referenceMeterVerifiedCount, 1)
        XCTAssertEqual(result.totalObservedSampleCount, 30)
        XCTAssertEqual(result.normalizedScore, 1.0, accuracy: 1e-9)
        XCTAssertEqual(result.failureRate, 0.0, accuracy: 1e-9)
        XCTAssertEqual(result.grade, .high)
        XCTAssertTrue(result.meetsPromotionGrade)
    }

    /// 同一報告者による重複報告が最新日時優先および決定的タイブレークで1件に集約されることを検証します。
    ///
    /// 責務: `reportedAt` 新しい順 → `observedSampleCount` 大 → `outcome.rawValue` 昇順の1報告者1票原則を確認します。
    func testDeduplicatesLatestPerReporterWithDeterministicTieBreakers() {
        let t1 = baseNow.addingTimeInterval(-300)
        let t2 = baseNow.addingTimeInterval(-100)

        // r1: 新しい日時 t2 (.successValid) が古い t1 (.negativeResponse) に勝つ
        // r2: 同日時 t2 では samples=12 (.successValid) が samples=5 (.timeout) に勝つ
        // r3: 同日時 t2・同 samples=10 では rawValue 昇順で "decodeError" < "successValid" となり .decodeError が選ばれる
        let forwardSignals: [PIDReliabilitySignal] = [
            makeSignal(reporter: "r1", outcome: .negativeResponse, samples: 50, reportedAt: t1),
            makeSignal(reporter: "r1", outcome: .successValid, ref: true, samples: 10, reportedAt: t2),
            makeSignal(reporter: "r2", outcome: .timeout, samples: 5, reportedAt: t2),
            makeSignal(reporter: "r2", outcome: .successValid, samples: 12, reportedAt: t2),
            makeSignal(reporter: "r3", outcome: .successValid, samples: 10, reportedAt: t2),
            makeSignal(reporter: "r3", outcome: .decodeError, samples: 10, reportedAt: t2)
        ]

        let forward = policy.evaluate(signals: forwardSignals, targetFormulaDigest: targetDigest, referenceNow: baseNow)
        let reversed = policy.evaluate(
            signals: forwardSignals.reversed(),
            targetFormulaDigest: targetDigest,
            referenceNow: baseNow
        )

        XCTAssertEqual(forward, reversed)
        XCTAssertEqual(forward.uniqueReporterCount, 3)
        XCTAssertEqual(forward.totalObservedSampleCount, 32)
        XCTAssertEqual(forward.referenceMeterVerifiedCount, 1)
        XCTAssertEqual(forward.failureRate, 1.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(forward.grade, .low)
    }

    /// サンプル数 0 の下限係数 `0.1` クランプ・上限 `1.0` クランプ・負スコア `0.0` クランプを検証します。
    ///
    /// 責務: `observedSampleCount == 0`/負値・過大値・全失敗時の重み付け閉形式数式が仕様通りであることを確認します。
    func testSampleFactorAndNegativeScoreClamping() {
        // r1, r2: successValid, samples=10 (weight=1.0 ずつ, sum=+2.0)
        // r3: negativeResponse, samples=0 (sampleFactor=0.1, weight=0.1, sum=-0.1)
        // totalWeight = 2.1, weightedSum = 1.9, score = 1.9 / 2.1
        let clampZeroSignals: [PIDReliabilitySignal] = [
            makeSignal(reporter: "r1", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r2", outcome: .successValid, samples: 25),
            makeSignal(reporter: "r3", outcome: .negativeResponse, samples: 0)
        ]
        let zeroSampleScore = policy.evaluate(
            signals: clampZeroSignals,
            targetFormulaDigest: targetDigest,
            referenceNow: baseNow
        )
        XCTAssertEqual(zeroSampleScore.totalObservedSampleCount, 35)
        XCTAssertEqual(zeroSampleScore.normalizedScore, 1.9 / 2.1, accuracy: 1e-9)

        // 負サンプル数も 0 に丸められ sampleFactor=0.1・全員負号時はスコア 0.0 下限クランプ
        let allNegativeSignals: [PIDReliabilitySignal] = [
            makeSignal(reporter: "r1", outcome: .negativeResponse, samples: -5),
            makeSignal(reporter: "r2", outcome: .successOutOfRange, samples: 1),
            makeSignal(reporter: "r3", outcome: .decodeError, samples: 1)
        ]
        let negativeResult = policy.evaluate(
            signals: allNegativeSignals,
            targetFormulaDigest: targetDigest,
            referenceNow: baseNow
        )
        XCTAssertEqual(negativeResult.totalObservedSampleCount, 2)
        XCTAssertEqual(negativeResult.normalizedScore, 0.0, accuracy: 1e-9)
        XCTAssertEqual(negativeResult.failureRate, 1.0, accuracy: 1e-9)
        XCTAssertEqual(negativeResult.grade, .low)
    }

    /// 参照器確認カウントが `.successValid` のみに加算され、非成功+参照器では `.high` にならないこと（C-1）を検証します。
    ///
    /// 責務: `.timeout`/`.negativeResponse` 等に参照器フラグがあっても `referenceMeterVerifiedCount == 0` で `.medium` になることを確認します。
    func testReferenceMeterCountOnlyCountsSuccessValidAndBlocksHighWhenZero() {
        var signals: [PIDReliabilitySignal] = (1...9).map {
            makeSignal(reporter: "ok-\($0)", outcome: .successValid, ref: false, samples: 10)
        }
        signals.append(makeSignal(reporter: "fail-ref", outcome: .timeout, ref: true, samples: 1))

        let result = policy.evaluate(signals: signals, targetFormulaDigest: targetDigest, referenceNow: baseNow)
        // weight: 9 * 1.0 + 1 * (2.0 * 0.1) = 9.2, sum: 9.0 - 0.08 = 8.92 => 8.92 / 9.2 >= 0.85
        XCTAssertEqual(result.uniqueReporterCount, 10)
        XCTAssertEqual(result.referenceMeterVerifiedCount, 0)
        XCTAssertGreaterThanOrEqual(result.normalizedScore, 0.85)
        XCTAssertEqual(result.failureRate, 0.10, accuracy: 1e-9)
        XCTAssertEqual(result.grade, .medium)
        XCTAssertFalse(result.meetsPromotionGrade)
    }

    /// MECE グレードの `.insufficient`・`.high`・`.medium` 境界値を検証します。
    ///
    /// 責務: 報告者数2/3、スコア0.85境界、失敗率0.10/0.15境界の分岐を確認します。
    func testMECEGradeBoundariesForInsufficientHighAndMedium() {
        // 1. .insufficient (独立報告者2名)
        let twoReporters = [
            makeSignal(reporter: "r1", outcome: .successValid, ref: true, samples: 10),
            makeSignal(reporter: "r2", outcome: .successValid, ref: true, samples: 10)
        ]
        XCTAssertEqual(
            policy.evaluate(signals: twoReporters, targetFormulaDigest: targetDigest, referenceNow: baseNow).grade,
            .insufficient
        )

        // 2. .high ちょうど境界 (score == 0.85, failureRate == 0.10, refCount == 2)
        // w: 2*2.0 + 7*1.0 + 1*1.0 = 12.0, sum: 4.0 + 7.0 - 0.8 = 10.2 => 10.2/12.0 = 0.85
        var exactHighSignals: [PIDReliabilitySignal] = [
            makeSignal(reporter: "ref-1", outcome: .successValid, ref: true, samples: 10),
            makeSignal(reporter: "ref-2", outcome: .successValid, ref: true, samples: 10),
            makeSignal(reporter: "fail-1", outcome: .successOutOfRange, ref: false, samples: 10)
        ]
        exactHighSignals.append(contentsOf: (1...7).map {
            makeSignal(reporter: "ok-\($0)", outcome: .successValid, ref: false, samples: 10)
        })
        let exactHigh = policy.evaluate(signals: exactHighSignals, targetFormulaDigest: targetDigest, referenceNow: baseNow)
        XCTAssertEqual(exactHigh.normalizedScore, 0.85, accuracy: 1e-9)
        XCTAssertEqual(exactHigh.failureRate, 0.10, accuracy: 1e-9)
        XCTAssertEqual(exactHigh.grade, .high)

        // 3. .medium (failureRate == 0.15 > 0.10 かつ <= 0.25、score >= 0.85、refCount >= 1)
        var rate015Signals: [PIDReliabilitySignal] = (1...17).map {
            makeSignal(reporter: "ok-\($0)", outcome: .successValid, ref: $0 <= 2, samples: 10)
        }
        rate015Signals.append(contentsOf: (1...3).map {
            makeSignal(reporter: "to-\($0)", outcome: .timeout, ref: false, samples: 5)
        })
        let rate015 = policy.evaluate(signals: rate015Signals, targetFormulaDigest: targetDigest, referenceNow: baseNow)
        XCTAssertEqual(rate015.failureRate, 0.15, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(rate015.normalizedScore, 0.85)
        XCTAssertEqual(rate015.grade, .medium)
    }

    /// MECE グレードの `.medium` 下限および `.low` 境界値を検証します。
    ///
    /// 責務: スコア0.60境界および失敗率0.25/>0.25境界の分岐を確認します。
    func testMECEGradeBoundariesForMediumLowerAndLow() {
        // 4. .medium (score == 0.60, failureRate == 0.20 <= 0.25)
        let exact060Signals: [PIDReliabilitySignal] = [
            makeSignal(reporter: "r1", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r2", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r3", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r4", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r5", outcome: .negativeResponse, samples: 10)
        ]
        let exact060 = policy.evaluate(signals: exact060Signals, targetFormulaDigest: targetDigest, referenceNow: baseNow)
        XCTAssertEqual(exact060.normalizedScore, 0.60, accuracy: 1e-9)
        XCTAssertEqual(exact060.failureRate, 0.20, accuracy: 1e-9)
        XCTAssertEqual(exact060.grade, .medium)

        // 5. .medium (failureRate == 0.25 境界、score >= 0.60)
        let exact025FailSignals: [PIDReliabilitySignal] = [
            makeSignal(reporter: "r1", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r2", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r3", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r4", outcome: .timeout, samples: 10)
        ]
        let exact025Fail = policy.evaluate(
            signals: exact025FailSignals,
            targetFormulaDigest: targetDigest,
            referenceNow: baseNow
        )
        XCTAssertEqual(exact025Fail.failureRate, 0.25, accuracy: 1e-9)
        XCTAssertEqual(exact025Fail.grade, .medium)

        // 6. .low (failureRate > 0.25 だが score >= 0.60: 7件中2件 .timeout(samples=1) => failureRate=2/7, score > 0.9)
        var highFailLowSignals: [PIDReliabilitySignal] = (1...5).map {
            makeSignal(reporter: "ok-\($0)", outcome: .successValid, ref: true, samples: 10)
        }
        highFailLowSignals.append(makeSignal(reporter: "t1", outcome: .timeout, samples: 1))
        highFailLowSignals.append(makeSignal(reporter: "t2", outcome: .timeout, samples: 1))
        let highFailLow = policy.evaluate(
            signals: highFailLowSignals,
            targetFormulaDigest: targetDigest,
            referenceNow: baseNow
        )
        XCTAssertGreaterThanOrEqual(highFailLow.normalizedScore, 0.60)
        XCTAssertGreaterThan(highFailLow.failureRate, 0.25)
        XCTAssertEqual(highFailLow.grade, .low)

        // 7. .low (failureRate == 0.25 だが score < 0.60)
        let lowScoreSignals: [PIDReliabilitySignal] = [
            makeSignal(reporter: "r1", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r2", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r3", outcome: .successValid, samples: 10),
            makeSignal(reporter: "r4", outcome: .timeout, ref: true, samples: 10)
        ]
        let lowScore = policy.evaluate(signals: lowScoreSignals, targetFormulaDigest: targetDigest, referenceNow: baseNow)
        XCTAssertEqual(lowScore.failureRate, 0.25, accuracy: 1e-9)
        XCTAssertEqual(lowScore.normalizedScore, 0.44, accuracy: 1e-9)
        XCTAssertEqual(lowScore.grade, .low)
    }

    /// 全結果種別の `scoreSign` 定数が期待通りであることを検証します。
    ///
    /// 責務: `PIDReliabilityReportOutcome` の重み符号定数に回帰がないことを確認します。
    func testOutcomeScoreSigns() {
        XCTAssertEqual(PIDReliabilityReportOutcome.successValid.scoreSign, 1.0, accuracy: 1e-9)
        XCTAssertEqual(PIDReliabilityReportOutcome.timeout.scoreSign, -0.4, accuracy: 1e-9)
        XCTAssertEqual(PIDReliabilityReportOutcome.successOutOfRange.scoreSign, -0.8, accuracy: 1e-9)
        XCTAssertEqual(PIDReliabilityReportOutcome.decodeError.scoreSign, -0.8, accuracy: 1e-9)
        XCTAssertEqual(PIDReliabilityReportOutcome.negativeResponse.scoreSign, -1.0, accuracy: 1e-9)
    }

    private func makeSignal(
        reporter: String,
        outcome: PIDReliabilityReportOutcome,
        ref: Bool = false,
        samples: Int,
        digest: String? = nil,
        reportedAt: Date? = nil
    ) -> PIDReliabilitySignal {
        PIDReliabilitySignal(
            reporterFingerprint: reporter,
            outcome: outcome,
            hasReferenceMeterVerification: ref,
            observedSampleCount: samples,
            reportedFormulaDigest: digest ?? targetDigest,
            reportedAt: reportedAt ?? baseNow
        )
    }
}
