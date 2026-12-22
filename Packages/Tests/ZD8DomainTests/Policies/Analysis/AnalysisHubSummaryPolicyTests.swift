import Foundation
import XCTest
@testable import ZD8Domain

/// `AnalysisHubSummaryPolicy` の加重平均統合・境界判定・同期カバレッジ・固定順カード・算出根拠を検証します。
final class AnalysisHubSummaryPolicyTests: XCTestCase {
    private let policy = AnalysisHubSummaryPolicy()

    /// 1 系統分のハブ入力を簡潔に構築します。
    ///
    /// 責務: 系統種別・データ有無・スコア・サンプル数・重みを指定した `SystemInput` を生成します。
    private func makeSystemInput(
        _ kind: AnalysisHubSystemKind,
        hasData: Bool = true,
        score: Double? = nil,
        samples: Int = 10,
        attention: Int = 0,
        weight: Double? = nil,
        highlightKey: String? = nil
    ) -> AnalysisHubDomainInputs.SystemInput {
        AnalysisHubDomainInputs.SystemInput(
            kind: kind,
            hasData: hasData,
            observationStabilityScore: score,
            sampleCount: samples,
            highlightSummaryKey: highlightKey,
            attentionTopicCount: attention,
            weight: weight
        )
    }

    /// 全 5 系統データあり時の加重平均および `.stable` / `.attentionRecommended` 境界判定を検証します。
    ///
    /// 責務: 既定重み（25/20/20/20/15）での正確な加重平均と 75.0 / 74.99 境界の傾向判定を確認します。
    func testAllFiveSystemsWeightedAverageAndStabilityBoundaries() {
        // 80*0.25 + 75*0.20 + 70*0.20 + 85*0.20 + 60*0.15 = 20 + 15 + 14 + 17 + 9 = 75.0 -> .stable
        let exactStableInputs = AnalysisHubDomainInputs(
            totalSessionCount: 10,
            analyzedSessionCount: 10,
            pendingDownloadSessionCount: 0,
            totalDistanceKilometers: 150.5,
            systemInputs: [
                makeSystemInput(.engine, score: 80.0, samples: 100, attention: 1),
                makeSystemInput(.thermalManagement, score: 75.0, samples: 80),
                makeSystemInput(.drivetrain, score: 70.0, samples: 60, attention: 2),
                makeSystemInput(.drivingBehavior, score: 85.0, samples: 50),
                makeSystemInput(.electrical, score: 60.0, samples: 40, attention: 1)
            ]
        )
        let exactStable = policy.summarize(exactStableInputs)
        XCTAssertEqual(exactStable.overallObservationStabilityScore ?? -1, 75.0, accuracy: 1e-9)
        XCTAssertEqual(exactStable.stabilityTrend, .stable)
        XCTAssertEqual(exactStable.activeSystemCount, 5)
        XCTAssertEqual(exactStable.totalSampleCount, 330)
        XCTAssertEqual(exactStable.totalAttentionTopicCount, 4)

        // 全体が 74.99 相当（全系統 74.99）-> .attentionRecommended
        let justBelow = policy.summarize(
            AnalysisHubDomainInputs(
                totalSessionCount: 5,
                analyzedSessionCount: 5,
                pendingDownloadSessionCount: 0,
                totalDistanceKilometers: 50,
                systemInputs: AnalysisHubSystemKind.allCases.map { makeSystemInput($0, score: 74.99) }
            )
        )
        XCTAssertEqual(justBelow.overallObservationStabilityScore ?? -1, 74.99, accuracy: 1e-9)
        XCTAssertEqual(justBelow.stabilityTrend, .attentionRecommended)

        // カスタムしきい値 (範囲外クランプ含む)
        let customHigh = AnalysisHubSummaryPolicy(stableScoreThreshold: 90.0).summarize(exactStableInputs)
        XCTAssertEqual(customHigh.stabilityTrend, .attentionRecommended)
        let clampedPolicy = AnalysisHubSummaryPolicy(stableScoreThreshold: 120.0)
        XCTAssertEqual(clampedPolicy.stableScoreThreshold, 100.0, accuracy: 1e-9)
    }

    /// 一部系統欠損時の残存系統加重平均および全系統不在時の `nil` / `.insufficientData` を検証します。
    ///
    /// 責務: 欠損系統が母数から除外され、全欠損時は `nil` かつ 5 カード全て `.insufficientData` になることを確認します。
    func testPartialMissingAndAllMissingSystemsBehavior() {
        // engine (80, 0.25) + electrical (60, 0.15) => (20 + 9) / 0.40 = 72.5
        let partial = policy.summarize(
            AnalysisHubDomainInputs(
                totalSessionCount: 4,
                analyzedSessionCount: 2,
                pendingDownloadSessionCount: 2,
                totalDistanceKilometers: 40.0,
                systemInputs: [
                    makeSystemInput(.engine, hasData: true, score: 80.0, samples: 20),
                    makeSystemInput(.thermalManagement, hasData: false, score: 99.0, samples: 5),
                    makeSystemInput(.electrical, hasData: true, score: 60.0, samples: 10)
                ]
            )
        )
        XCTAssertEqual(partial.overallObservationStabilityScore ?? -1, 72.5, accuracy: 1e-9)
        XCTAssertEqual(partial.stabilityTrend, .attentionRecommended)
        XCTAssertEqual(partial.activeSystemCount, 2)
        let thermalCard = partial.systemCards.first { $0.kind == .thermalManagement }
        XCTAssertEqual(thermalCard?.stabilityTrend, .insufficientData)
        XCTAssertEqual(thermalCard?.weightUsed ?? -1, 0.0, accuracy: 1e-9)
        XCTAssertNil(thermalCard?.observationStabilityScore)

        // 全系統不在
        let allMissing = policy.summarize(
            AnalysisHubDomainInputs(
                totalSessionCount: 0,
                analyzedSessionCount: 0,
                pendingDownloadSessionCount: 0,
                totalDistanceKilometers: -10.0,
                systemInputs: []
            )
        )
        XCTAssertNil(allMissing.overallObservationStabilityScore)
        XCTAssertEqual(allMissing.stabilityTrend, .insufficientData)
        XCTAssertEqual(allMissing.activeSystemCount, 0)
        XCTAssertEqual(allMissing.totalDistanceKilometers, 0.0, accuracy: 1e-9)
        XCTAssertEqual(allMissing.systemCards.count, 5)
        XCTAssertTrue(allMissing.systemCards.allSatisfy { $0.stabilityTrend == .insufficientData && !$0.hasData })
        XCTAssertTrue(allMissing.evidence.extractionConditions.contains { $0.contains("none") })
    }

    /// 同期カバレッジ率（0 件 / 部分 / 100% / 超過ガード）を検証します。
    ///
    /// 責務: 0 件時 `0.0`、部分進捗、100%、総数超過時の `1.0` クランプを確認します。
    func testSyncCoverageRateBoundariesAndOverflowGuard() {
        let cases: [(total: Int, analyzed: Int, expected: Double)] = [
            (0, 0, 0.0),
            (0, 3, 0.0),
            (10, 4, 0.4),
            (5, 5, 1.0),
            (3, 7, 1.0)
        ]
        for entry in cases {
            let result = policy.summarize(
                AnalysisHubDomainInputs(
                    totalSessionCount: entry.total,
                    analyzedSessionCount: entry.analyzed,
                    pendingDownloadSessionCount: max(0, entry.total - entry.analyzed),
                    totalDistanceKilometers: 0,
                    systemInputs: []
                )
            )
            XCTAssertEqual(result.syncCoverageRate, entry.expected, accuracy: 1e-9)
        }
    }

    /// 5 系統固定順カード・整備ケア目安件数・重複入力・重みおよびスコアサニタイズを検証します。
    ///
    /// 責務: 逆順入力でも固定順に整列し、負値/超過スコア・NaN/負重み・重複入力が安全に正規化されることを確認します。
    func testFixedOrderCardsMaintenanceCountsAndSanitization() {
        let inputs = AnalysisHubDomainInputs(
            totalSessionCount: 12,
            analyzedSessionCount: 9,
            pendingDownloadSessionCount: 3,
            pendingDownloadEstimatedBytes: 1_048_576,
            totalDistanceKilometers: .nan,
            systemInputs: [
                makeSystemInput(.electrical, score: 150.0, samples: 15, weight: -0.5, highlightKey: "elec.key"), // score->100, weight->default(0.15)
                makeSystemInput(.drivingBehavior, hasData: false, score: 50.0),
                makeSystemInput(.drivingBehavior, hasData: true, score: -20.0, samples: 12, weight: 0.35), // 重複は hasData 優先, score->0
                makeSystemInput(.drivetrain, hasData: true, score: .nan, samples: 8), // NaN score -> weight 0
                makeSystemInput(.thermalManagement, score: 80.0, samples: 10, weight: 0.0), // weight 0 -> 除外
                makeSystemInput(.engine, score: 80.0, samples: 20, weight: 0.5)
            ],
            maintenanceCareItemCount: 7,
            maintenanceAttentionCount: 2
        )
        let result = policy.summarize(inputs)
        XCTAssertEqual(
            result.systemCards.map(\.kind),
            [.engine, .thermalManagement, .drivetrain, .drivingBehavior, .electrical]
        )
        XCTAssertEqual(result.totalDistanceKilometers, 0.0, accuracy: 1e-9)
        XCTAssertEqual(result.pendingDownloadSessionCount, 3)
        XCTAssertEqual(result.pendingDownloadEstimatedBytes, 1_048_576)
        XCTAssertEqual(result.maintenanceCareItemCount, 7)
        XCTAssertEqual(result.maintenanceAttentionCount, 2)

        // 有効重み持ち: engine(80*0.5=40), drivingBehavior(0*0.35=0), electrical(100*0.15=15) / (0.5+0.35+0.15=1.0) = 55.0
        XCTAssertEqual(result.overallObservationStabilityScore ?? -1, 55.0, accuracy: 1e-9)
        XCTAssertEqual(result.systemCards[0].weightUsed, 0.5, accuracy: 1e-9)
        XCTAssertEqual(result.systemCards[2].stabilityTrend, .insufficientData) // NaN score
        XCTAssertEqual(result.systemCards[3].observationStabilityScore ?? -1, 0.0, accuracy: 1e-9)
        XCTAssertEqual(result.systemCards[4].observationStabilityScore ?? -1, 100.0, accuracy: 1e-9)
        XCTAssertEqual(result.systemCards[4].highlightSummaryKey, "elec.key")
    }

    /// 共通天候フィルタ別の算出根拠（`CalculationEvidenceDescriptor`）とローカライズキーを検証します。
    ///
    /// 責務: 6 種の天候フィルタに対応する `usedWeatherMetrics` 開示と識別子・タイトルキー整合を確認します。
    func testEvidenceWeatherMetricsAndLocalizationKeys() {
        let filterExpectations: [(AnalysisWeatherFilter, [AnalysisWeatherMetricKind])] = [
            (.all, []),
            (.dryAndClear, [.precipitationIntensityMillimetersPerHour, .humidityRatio, .windSpeedMetersPerSecond, .conditionCode]),
            (.rainOrWet, [.precipitationIntensityMillimetersPerHour, .humidityRatio, .windSpeedMetersPerSecond, .conditionCode]),
            (.strongWind, [.windSpeedMetersPerSecond]),
            (.lowTemperature, [.temperatureCelsius]),
            (.highTemperature, [.temperatureCelsius])
        ]
        for (filter, expectedMetrics) in filterExpectations {
            let result = policy.summarize(
                AnalysisHubDomainInputs(
                    totalSessionCount: 2,
                    analyzedSessionCount: 2,
                    pendingDownloadSessionCount: 0,
                    totalDistanceKilometers: 30,
                    appliedWeatherFilter: filter,
                    systemInputs: [makeSystemInput(.engine, score: 82.0, samples: 25)]
                )
            )
            XCTAssertEqual(result.appliedWeatherFilter, filter)
            XCTAssertEqual(result.evidence.title, "analysis.hub.overall_stability.title")
            XCTAssertEqual(result.evidence.usedWeatherMetrics, expectedMetrics)
            XCTAssertEqual(result.evidence.sampleCount, 25)
            XCTAssertTrue(result.evidence.formulaExpression.contains("Score_hub"))
            XCTAssertEqual(result.evidence.referenceThresholds.count, 2)
        }

        XCTAssertEqual(AnalysisHubSystemKind.engine.id, "engine")
        XCTAssertEqual(AnalysisHubSystemKind.electrical.titleKey, "analysis.hub.system.electrical.title")
        XCTAssertEqual(
            AnalysisHubSummaryResult.StabilityTrend.attentionRecommended.localizationKey,
            "analysis.hub.stability_trend.attentionRecommended"
        )
    }
}
