import Foundation
import XCTest
@testable import ZD8Domain

/// `AcquisitionLoadSummaryPolicy` と `ConnectionSessionAcquisitionLoadSummary` の境界・4条件ガード・バッチ集計を検証します。
final class AcquisitionLoadSummaryPolicyTests: XCTestCase {
    private let policy = AcquisitionLoadSummaryPolicy()

    /// `highFrequencyPIDCount == 0` 時に `effectiveStandardHighRateHz` が必ず `nil` になることを検証します。
    ///
    /// 責務: `.high` PID 不在セッションで実測高頻度レートを捏造しない必須境界を確認します。
    func testHighFrequencyZeroReturnsNilEffectiveStandardHighRateHz() {
        let summary = policy.evaluate(
            validElapsedSeconds: 200.0,
            completedBatchCount: 100,
            hasExtendedHeaderPID: true,
            activePIDCount: 30,
            highFrequencyPIDCount: 0
        )

        XCTAssertNil(summary.effectiveStandardHighRateHz)
        XCTAssertEqual(summary.averageRoundDurationSeconds ?? -1, 2.0, accuracy: 1e-9)
        XCTAssertTrue(summary.isRateDegradedOrHighLoad)

        let fastZeroHigh = policy.evaluate(
            validElapsedSeconds: 200.0,
            completedBatchCount: 200,
            hasExtendedHeaderPID: true,
            activePIDCount: 30,
            highFrequencyPIDCount: 0
        )
        XCTAssertNil(fastZeroHigh.effectiveStandardHighRateHz)
        XCTAssertEqual(fastZeroHigh.averageRoundDurationSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertFalse(fastZeroHigh.isRateDegradedOrHighLoad)
    }

    /// 誤報防止 4 条件 AND ガードで、各条件が 1 つでも未達なら `false` となることを検証します。
    ///
    /// 責務: 時間不足（179.9s）、件数不足（9件）、レート正常、高負荷寄与なしの単独未達で誤報しないことを確認します。
    func testFalsePositiveFourConditionGuardRequiresAllFourConditions() {
        // 条件1未達: 179.9秒 (< 180.0s)
        let shortElapsed = policy.evaluate(
            validElapsedSeconds: 179.9,
            completedBatchCount: 100,
            hasExtendedHeaderPID: true,
            activePIDCount: 30,
            highFrequencyPIDCount: 10
        )
        XCTAssertFalse(shortElapsed.isRateDegradedOrHighLoad)

        // 条件2未達: 9バッチ (< 10)
        let fewBatches = policy.evaluate(
            validElapsedSeconds: 200.0,
            completedBatchCount: 9,
            hasExtendedHeaderPID: true,
            activePIDCount: 30,
            highFrequencyPIDCount: 10
        )
        XCTAssertFalse(fewBatches.isRateDegradedOrHighLoad)

        // 条件3未達: レート正常 (1.0 Hz かつ 平均周回 1.0s < 1.5s)
        let normalRate = policy.evaluate(
            validElapsedSeconds: 200.0,
            completedBatchCount: 200,
            hasExtendedHeaderPID: true,
            activePIDCount: 30,
            highFrequencyPIDCount: 10
        )
        XCTAssertEqual(normalRate.effectiveStandardHighRateHz ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(normalRate.averageRoundDurationSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertFalse(normalRate.isRateDegradedOrHighLoad)

        // 条件4未達: 拡張ヘッダーなし && activePIDCount == 24 (< 25) && highFrequencyPIDCount == 7 (< 8)
        let lowLoad = policy.evaluate(
            validElapsedSeconds: 200.0,
            completedBatchCount: 100,
            hasExtendedHeaderPID: false,
            activePIDCount: 24,
            highFrequencyPIDCount: 7
        )
        XCTAssertFalse(lowLoad.isRateDegradedOrHighLoad)
    }

    /// 誤報防止 4 条件がすべて成立する場合の各パス（高頻度レート低下 / 周回時間遅延 × 負荷寄与3分岐）を検証します。
    ///
    /// 責務: `effectiveStandardHighRateHz < 1.0` と `averageRoundDurationSeconds >= 1.5` 及び3種の高負荷条件が `true` となることを確認します。
    func testFourConditionsMetAcrossDegradationAndLoadContributionPaths() {
        // パスA: effectiveStandardHighRateHz < 1.0 かつ averageRoundDurationSeconds < 1.5 (例: 180s, 150batch -> 0.833Hz, 1.2s)
        // + 拡張ヘッダーあり
        let byHighRateAndHeader = policy.evaluate(
            validElapsedSeconds: 180.0,
            completedBatchCount: 150,
            hasExtendedHeaderPID: true,
            activePIDCount: 10,
            highFrequencyPIDCount: 2
        )
        XCTAssertTrue(byHighRateAndHeader.isRateDegradedOrHighLoad)
        XCTAssertLessThan(byHighRateAndHeader.effectiveStandardHighRateHz ?? 99, 1.0)
        XCTAssertLessThan(byHighRateAndHeader.averageRoundDurationSeconds ?? 99, 1.5)

        // パスB: averageRoundDurationSeconds >= 1.5 (highFrequencyPIDCount == 0 でも成立) + activePIDCount >= 25
        let byRoundDurationAndActiveCount = policy.evaluate(
            validElapsedSeconds: 180.0,
            completedBatchCount: 120,
            hasExtendedHeaderPID: false,
            activePIDCount: 25,
            highFrequencyPIDCount: 0
        )
        XCTAssertNil(byRoundDurationAndActiveCount.effectiveStandardHighRateHz)
        XCTAssertEqual(byRoundDurationAndActiveCount.averageRoundDurationSeconds ?? -1, 1.5, accuracy: 1e-9)
        XCTAssertTrue(byRoundDurationAndActiveCount.isRateDegradedOrHighLoad)

        // パスC: highFrequencyPIDCount >= 8 単独で条件4を満たす
        let byHighFrequencyCount = policy.evaluate(
            validElapsedSeconds: 180.0,
            completedBatchCount: 120,
            hasExtendedHeaderPID: false,
            activePIDCount: 8,
            highFrequencyPIDCount: 8
        )
        XCTAssertTrue(byHighFrequencyCount.isRateDegradedOrHighLoad)
    }

    /// `evaluate(batches:...)` が `.completed` のみを集計し、未完了・失敗バッチを除外することを検証します。
    ///
    /// 責務: `.failed`・`.terminatedUnknown`・未確定バッチが有効時間・完了件数に混入しないことを確認します。
    func testEvaluateBatchesCountsOnlyCompletedBatchesAndExcludesOthers() throws {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        var batches: [AcquisitionBatchEvidence] = []
        for idx in 0..<10 {
            let start = base.addingTimeInterval(Double(idx * 20))
            let end = start.addingTimeInterval(18.0)
            batches.append(try makeBatch(ordinal: idx, state: .completed, startedAt: start, completedAt: end))
        }
        batches.append(try makeBatch(
            ordinal: 10,
            state: .failed,
            startedAt: base.addingTimeInterval(200),
            completedAt: base.addingTimeInterval(250),
            failure: .cancelled
        ))
        batches.append(try makeBatch(
            ordinal: 11,
            state: .terminatedUnknown,
            startedAt: base.addingTimeInterval(260),
            completedAt: base.addingTimeInterval(300),
            failure: .processTerminated
        ))
        batches.append(try makeBatch(
            ordinal: 12,
            state: nil,
            startedAt: base.addingTimeInterval(310),
            completedAt: nil,
            failure: nil
        ))

        let summary = policy.evaluate(
            batches: batches,
            hasExtendedHeaderPID: false,
            activePIDCount: 26,
            highFrequencyPIDCount: 4
        )

        XCTAssertEqual(summary.completedBatchCount, 10)
        XCTAssertEqual(summary.validElapsedSeconds, 180.0, accuracy: 1e-6)
        XCTAssertEqual(summary.averageRoundDurationSeconds ?? -1, 18.0, accuracy: 1e-6)
        XCTAssertEqual(summary.effectiveStandardHighRateHz ?? -1, 10.0 / 180.0, accuracy: 1e-6)
        XCTAssertTrue(summary.isRateDegradedOrHighLoad)
    }

    /// 負値や非有限数（NaN / Infinity）を安全に 0 クランプし、`Codable` 往復することを検証します。
    ///
    /// 責務: 異常入力で NaN 伝播やクラッシュを起こさず、値型が往復保存できることを確認します。
    func testHandlesNegativeAndNonFiniteInputsAndCodableRoundTrip() throws {
        for badElapsed in [-10.0, .nan, .infinity, -.infinity] {
            let summary = policy.evaluate(
                validElapsedSeconds: badElapsed,
                completedBatchCount: -3,
                hasExtendedHeaderPID: true,
                activePIDCount: -1,
                highFrequencyPIDCount: -5
            )
            XCTAssertEqual(summary.validElapsedSeconds, 0)
            XCTAssertEqual(summary.completedBatchCount, 0)
            XCTAssertEqual(summary.activePIDCount, 0)
            XCTAssertEqual(summary.highFrequencyPIDCount, 0)
            XCTAssertNil(summary.averageRoundDurationSeconds)
            XCTAssertNil(summary.effectiveStandardHighRateHz)
            XCTAssertFalse(summary.isRateDegradedOrHighLoad)
        }

        let valid = policy.evaluate(
            validElapsedSeconds: 200.0,
            completedBatchCount: 100,
            hasExtendedHeaderPID: true,
            activePIDCount: 30,
            highFrequencyPIDCount: 10
        )
        let decoded = try JSONDecoder().decode(
            ConnectionSessionAcquisitionLoadSummary.self,
            from: JSONEncoder().encode(valid)
        )
        XCTAssertEqual(decoded, valid)
    }

    private func makeBatch(
        ordinal: Int,
        state: AcquisitionBatchCompletionState?,
        startedAt: Date,
        completedAt: Date?,
        failure: AcquisitionBatchFailure? = nil
    ) throws -> AcquisitionBatchEvidence {
        let req = try PIDRequestEvidence(
            requestOrdinal: 0,
            manifestPIDOrdinal: 0,
            dispatchState: state == nil ? .selectedOnly : .terminal,
            transportOutcome: state == .completed ? .responded : (state == nil ? nil : .cancelled),
            valueOutcome: state == .completed ? .decodedValid : .notEvaluated,
            rawSequence: state == .completed ? Int64(ordinal + 1) : nil,
            elapsedNanoseconds: state == nil ? nil : 100,
            reasonCode: nil
        )
        return try AcquisitionBatchEvidence(
            identity: AcquisitionBatchIdentity(ordinal: Int64(ordinal)),
            generation: 1,
            policyTick: UInt(ordinal),
            isSelectionEvaluationComplete: state != nil,
            startedAt: startedAt,
            completionState: state,
            completedAt: completedAt,
            failure: failure,
            requests: [req]
        )
    }
}
