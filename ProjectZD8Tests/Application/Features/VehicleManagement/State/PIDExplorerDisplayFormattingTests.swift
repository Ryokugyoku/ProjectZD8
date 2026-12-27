import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `PIDExplorerDisplayFormatting` の頻度ラベル・信頼性配色トーン・統計要約整形および境界値耐性を検証します。
final class PIDExplorerDisplayFormattingTests: XCTestCase {
    /// `pollingTierTitleKey(for:)` が全 `OBDPIDPollingTier` ケースを一意の正規ローカライズキーへ変換することを検証します。
    ///
    /// 責務: `.high` / `.normal` / `.low` の全ケースが重複なく期待キーへ対応付けられることを確認します。
    func testPollingTierTitleKeyCoversAllTiersUniquely() {
        let expected: [(OBDPIDPollingTier, String)] = [
            (.high, "pid_explorer.polling_tier.high"),
            (.normal, "pid_explorer.polling_tier.normal"),
            (.low, "pid_explorer.polling_tier.low"),
        ]

        XCTAssertEqual(Set(expected.map(\.0)), Set(OBDPIDPollingTier.allCases))
        for (tier, key) in expected {
            XCTAssertEqual(PIDExplorerDisplayFormatting.pollingTierTitleKey(for: tier), key)
        }

        let mappedKeys = OBDPIDPollingTier.allCases.map {
            PIDExplorerDisplayFormatting.pollingTierTitleKey(for: $0)
        }
        XCTAssertEqual(Set(mappedKeys).count, OBDPIDPollingTier.allCases.count)
    }

    /// `reliabilityGradeKey(for:)` と `reliabilityGradeTone(for:)` が全グレードを期待キー・配色へ変換することを検証します。
    ///
    /// 責務: `PIDReliabilityGrade.allCases` 全ケースの文言キーと `ReliabilityTone` 割り当て、および `ReliabilityTone` の識別性を確認します。
    func testReliabilityGradeKeyAndToneCoverAllGrades() {
        let expected: [(PIDReliabilityGrade, String, PIDExplorerDisplayFormatting.ReliabilityTone, String)] = [
            (.high, "pid_explorer.reliability_grade.high", .healthyGreen, "healthyGreen"),
            (.medium, "pid_explorer.reliability_grade.medium", .accentCyan, "accentCyan"),
            (.low, "pid_explorer.reliability_grade.low", .warningOrange, "warningOrange"),
            (.insufficient, "pid_explorer.reliability_grade.insufficient", .neutral, "neutral"),
        ]

        XCTAssertEqual(Set(expected.map(\.0)), Set(PIDReliabilityGrade.allCases))
        XCTAssertEqual(Set(expected.map(\.2)).count, 4)

        for (grade, key, tone, rawTone) in expected {
            XCTAssertEqual(PIDExplorerDisplayFormatting.reliabilityGradeKey(for: grade), key)
            XCTAssertEqual(PIDExplorerDisplayFormatting.reliabilityGradeTone(for: grade), tone)
            XCTAssertEqual(tone.rawValue, rawTone)
        }

        let mappedKeys = PIDReliabilityGrade.allCases.map {
            PIDExplorerDisplayFormatting.reliabilityGradeKey(for: $0)
        }
        XCTAssertEqual(Set(mappedKeys).count, PIDReliabilityGrade.allCases.count)
    }

    /// `reliabilityMetricsSummary(for:)` が通常値の四捨五入・件数・キー・配色を一貫して構築することを検証します。
    ///
    /// 責務: 正常スコア入力に対してパーセント整形（`"87%"` / `"13%"`）と全属性が正しく設定されることを確認します。
    func testReliabilityMetricsSummaryFormatsTypicalScoreAndAllGrades() {
        XCTAssertEqual(
            PIDExplorerDisplayFormatting.reliabilityMetricsFormatKey,
            "pid_explorer.reliability.metrics_summary %lld %lld %@ %lld"
        )

        let score = makeScore(
            normalizedScore: 0.874,
            failureRate: 0.126,
            uniqueReporterCount: 3,
            referenceMeterVerifiedCount: 1,
            totalObservedSampleCount: 42,
            grade: .high
        )

        let summary = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(for: score)
        let expected = PIDExplorerDisplayFormatting.ReliabilityMetricsSummary(
            scorePercentText: "87%",
            failurePercentText: "13%",
            totalSampleCount: 42,
            uniqueReporterCount: 3,
            referenceVerifiedCount: 1,
            gradeKey: "pid_explorer.reliability_grade.high",
            tone: .healthyGreen,
            metricsFormatKey: "pid_explorer.reliability.metrics_summary %lld %lld %@ %lld"
        )
        XCTAssertEqual(summary, expected)

        let mediumSummary = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(normalizedScore: 0.65, failureRate: 0.2, grade: .medium)
        )
        XCTAssertEqual(mediumSummary.gradeKey, "pid_explorer.reliability_grade.medium")
        XCTAssertEqual(mediumSummary.tone, .accentCyan)

        let lowSummary = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(normalizedScore: 0.35, failureRate: 0.55, grade: .low)
        )
        XCTAssertEqual(lowSummary.gradeKey, "pid_explorer.reliability_grade.low")
        XCTAssertEqual(lowSummary.tone, .warningOrange)

        let insufficientSummary = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(normalizedScore: 0.0, failureRate: 0.0, grade: .insufficient)
        )
        XCTAssertEqual(insufficientSummary.gradeKey, "pid_explorer.reliability_grade.insufficient")
        XCTAssertEqual(insufficientSummary.tone, .neutral)
    }

    /// `reliabilityMetricsSummary(for:)` の丸め境界・0/100クランプ・非有限値・負数件数正規化を検証します。
    ///
    /// 責務: 範囲外比率・`NaN`・無限大・負数カウントの入力時でも破綻せず安全な表示値へ正規化されることを確認します。
    func testReliabilityMetricsSummaryClampsBoundariesNonFiniteAndNegativeCounts() {
        let exactZero = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(
                normalizedScore: 0.0,
                failureRate: 1.0,
                uniqueReporterCount: 0,
                referenceMeterVerifiedCount: 0,
                totalObservedSampleCount: 0,
                grade: .low
            )
        )
        XCTAssertEqual(exactZero.scorePercentText, "0%")
        XCTAssertEqual(exactZero.failurePercentText, "100%")
        XCTAssertEqual(exactZero.totalSampleCount, 0)
        XCTAssertEqual(exactZero.uniqueReporterCount, 0)
        XCTAssertEqual(exactZero.referenceVerifiedCount, 0)

        let roundingLow = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(normalizedScore: 0.004, failureRate: 0.005, grade: .low)
        )
        XCTAssertEqual(roundingLow.scorePercentText, "0%")
        XCTAssertEqual(roundingLow.failurePercentText, "1%")

        let roundingHigh = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(normalizedScore: 0.994, failureRate: 0.995, grade: .high)
        )
        XCTAssertEqual(roundingHigh.scorePercentText, "99%")
        XCTAssertEqual(roundingHigh.failurePercentText, "100%")

        let outOfRange = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(
                normalizedScore: -0.25,
                failureRate: 1.5,
                uniqueReporterCount: -2,
                referenceMeterVerifiedCount: -1,
                totalObservedSampleCount: -10,
                grade: .insufficient
            )
        )
        XCTAssertEqual(outOfRange.scorePercentText, "0%")
        XCTAssertEqual(outOfRange.failurePercentText, "100%")
        XCTAssertEqual(outOfRange.totalSampleCount, 0)
        XCTAssertEqual(outOfRange.uniqueReporterCount, 0)
        XCTAssertEqual(outOfRange.referenceVerifiedCount, 0)

        let nanInputs = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(normalizedScore: .nan, failureRate: .signalingNaN, grade: .insufficient)
        )
        XCTAssertEqual(nanInputs.scorePercentText, "0%")
        XCTAssertEqual(nanInputs.failurePercentText, "0%")

        let infiniteInputs = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(
            for: makeScore(normalizedScore: .infinity, failureRate: -.infinity, grade: .insufficient)
        )
        XCTAssertEqual(infiniteInputs.scorePercentText, "0%")
        XCTAssertEqual(infiniteInputs.failurePercentText, "0%")
    }

    /// テスト用の `PIDReliabilityScore` を生成するヘルパーです。
    ///
    /// 責務: 検証したい数値・グレードのみを差し替えて `PIDReliabilityScore` インスタンスを組み立てます。
    private func makeScore(
        normalizedScore: Double,
        failureRate: Double,
        uniqueReporterCount: Int = 1,
        referenceMeterVerifiedCount: Int = 0,
        totalObservedSampleCount: Int = 10,
        grade: PIDReliabilityGrade
    ) -> PIDReliabilityScore {
        PIDReliabilityScore(
            targetFormulaDigest: "sha256:test",
            normalizedScore: normalizedScore,
            failureRate: failureRate,
            uniqueReporterCount: uniqueReporterCount,
            referenceMeterVerifiedCount: referenceMeterVerifiedCount,
            totalObservedSampleCount: totalObservedSampleCount,
            grade: grade,
            evaluatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }
}
