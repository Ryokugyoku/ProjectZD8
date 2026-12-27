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

    /// 標準 PID のみ入力時のスコア・重み配分が拡張対応後も 100% 不変であり、拡張のみ系統が母数を歪めないことを検証します。
    ///
    /// 責務: 標準系統のみの加重平均と拡張のみ系統混在時の標準系統スコア・重み完全一致、および標準＋拡張併用時のサンプル合算を確認します。
    func testStandardPIDOnlyScoreAndWeightsInvariantWithExtendedCoexistence() {
        let standardOnlyInputs = AnalysisHubDomainInputs(
            totalSessionCount: 8,
            analyzedSessionCount: 8,
            pendingDownloadSessionCount: 0,
            totalDistanceKilometers: 120.0,
            systemInputs: [
                makeSystemInput(.engine, score: 88.0, samples: 40, weight: 0.25),
                makeSystemInput(.drivetrain, score: 72.0, samples: 30, weight: 0.20)
            ]
        )
        let standardResult = policy.summarize(standardOnlyInputs)
        // (88*0.25 + 72*0.20) / (0.25 + 0.20) = (22 + 14.4) / 0.45 = 80.888...
        let expectedScore = (88.0 * 0.25 + 72.0 * 0.20) / 0.45
        XCTAssertEqual(standardResult.overallObservationStabilityScore ?? -1, expectedScore, accuracy: 1e-9)
        XCTAssertEqual(standardResult.stabilityTrend, .stable)
        XCTAssertEqual(standardResult.systemCards[0].weightUsed, 0.25, accuracy: 1e-9)
        XCTAssertEqual(standardResult.systemCards[2].weightUsed, 0.20, accuracy: 1e-9)
        XCTAssertFalse(standardResult.evidence.limitations.contains { $0.contains("拡張観察データのみ保持する系統") })

        // 拡張のみ系統を追加しても標準系統のスコア・重み・全体加重平均は不変
        let mixedInputs = AnalysisHubDomainInputs(
            totalSessionCount: 8,
            analyzedSessionCount: 8,
            pendingDownloadSessionCount: 0,
            totalDistanceKilometers: 120.0,
            systemInputs: standardOnlyInputs.systemInputs + [
                AnalysisHubDomainInputs.SystemInput(
                    kind: .electrical,
                    hasData: false,
                    observationStabilityScore: 99.0,
                    sampleCount: 0,
                    weight: 0.5,
                    hasExtendedDataOnly: true,
                    extendedSampleCount: 25
                )
            ]
        )
        let mixedResult = policy.summarize(mixedInputs)
        XCTAssertEqual(mixedResult.overallObservationStabilityScore ?? -1, expectedScore, accuracy: 1e-9)
        XCTAssertEqual(mixedResult.systemCards[0].weightUsed, 0.25, accuracy: 1e-9)
        XCTAssertEqual(mixedResult.systemCards[2].weightUsed, 0.20, accuracy: 1e-9)
        XCTAssertEqual(mixedResult.systemCards[4].weightUsed, 0.0, accuracy: 1e-9)
        XCTAssertEqual(mixedResult.activeSystemCount, 3)
        XCTAssertEqual(mixedResult.totalSampleCount, 95)

        // 標準 PID + 拡張サンプル併用時は標準スコア・重みを維持し、サンプル数のみ合算され、拡張のみ注記は出ない
        let combinedStandardAndExtended = policy.summarize(
            AnalysisHubDomainInputs(
                totalSessionCount: 4,
                analyzedSessionCount: 4,
                pendingDownloadSessionCount: 0,
                totalDistanceKilometers: 50.0,
                systemInputs: [
                    AnalysisHubDomainInputs.SystemInput(
                        kind: .engine,
                        hasData: true,
                        observationStabilityScore: 84.0,
                        sampleCount: 30,
                        hasExtendedDataOnly: false,
                        extendedSampleCount: 15
                    )
                ]
            )
        )
        XCTAssertEqual(combinedStandardAndExtended.overallObservationStabilityScore ?? -1, 84.0, accuracy: 1e-9)
        XCTAssertEqual(combinedStandardAndExtended.systemCards[0].sampleCount, 45)
        XCTAssertEqual(combinedStandardAndExtended.systemCards[0].weightUsed, AnalysisHubSystemKind.engine.defaultWeight, accuracy: 1e-9)
        XCTAssertFalse(combinedStandardAndExtended.evidence.limitations.contains { $0.contains("拡張観察データのみ保持する系統") })
    }

    /// 拡張 `verified` のみ系統のカード生成・算出根拠注記・フォールバック集計を検証します。
    ///
    /// 責務: `hasData: true`・`score: nil`・`weightUsed: 0`・`sampleCount: N`・専用注記出力および `extendedSampleCount == 0` 時のフォールバックを確認します。
    func testExtendedVerifiedOnlySystemCardAndEvidence() {
        let extendedOnlyInput = AnalysisHubDomainInputs.SystemInput(
            kind: .electrical,
            hasData: false,
            observationStabilityScore: 95.0,
            sampleCount: 0,
            highlightSummaryKey: "elec.extended.key",
            attentionTopicCount: 2,
            weight: 0.4,
            hasExtendedDataOnly: true,
            extendedSampleCount: 42
        )
        let result = policy.summarize(
            AnalysisHubDomainInputs(
                totalSessionCount: 3,
                analyzedSessionCount: 3,
                pendingDownloadSessionCount: 0,
                totalDistanceKilometers: 45.0,
                systemInputs: [extendedOnlyInput]
            )
        )
        XCTAssertNil(result.overallObservationStabilityScore)
        XCTAssertEqual(result.stabilityTrend, .insufficientData)
        XCTAssertEqual(result.activeSystemCount, 1)
        XCTAssertEqual(result.totalSampleCount, 42)
        XCTAssertEqual(result.totalAttentionTopicCount, 2)
        XCTAssertTrue(result.evidence.limitations.contains { $0.contains("拡張観察データのみ保持する系統") })

        let electricalCard = result.systemCards[4]
        XCTAssertTrue(electricalCard.hasData)
        XCTAssertNil(electricalCard.observationStabilityScore)
        XCTAssertEqual(electricalCard.stabilityTrend, .insufficientData)
        XCTAssertEqual(electricalCard.weightUsed, 0.0, accuracy: 1e-9)
        XCTAssertEqual(electricalCard.sampleCount, 42)
        XCTAssertEqual(electricalCard.highlightSummaryKey, "elec.extended.key")
        XCTAssertTrue(AnalysisHubSummaryPolicy.isExtendedObservationOnly(electricalCard))
        XCTAssertFalse(AnalysisHubSummaryPolicy.isExtendedObservationOnly(result.systemCards[0]))

        // hasExtendedDataOnly == false でも hasData == false && extendedSampleCount > 0 なら拡張のみ扱い
        let implicitExtended = policy.summarize(
            AnalysisHubDomainInputs(
                totalSessionCount: 1,
                analyzedSessionCount: 1,
                pendingDownloadSessionCount: 0,
                totalDistanceKilometers: 10.0,
                systemInputs: [
                    AnalysisHubDomainInputs.SystemInput(
                        kind: .drivetrain,
                        hasData: false,
                        sampleCount: 0,
                        hasExtendedDataOnly: false,
                        extendedSampleCount: 18
                    ),
                    AnalysisHubDomainInputs.SystemInput(
                        kind: .thermalManagement,
                        hasData: true,
                        sampleCount: 12,
                        hasExtendedDataOnly: true,
                        extendedSampleCount: 0
                    )
                ]
            )
        )
        XCTAssertTrue(implicitExtended.systemCards[2].hasData)
        XCTAssertEqual(implicitExtended.systemCards[2].sampleCount, 18)
        XCTAssertTrue(implicitExtended.systemCards[1].hasData)
        XCTAssertEqual(implicitExtended.systemCards[1].sampleCount, 12)
        XCTAssertTrue(implicitExtended.evidence.limitations.contains { $0.contains("拡張観察データのみ保持する系統") })
    }

    /// 同一系統の重複入力における優先順位（標準有効 ＞ 拡張のみ有効 ＞ 不在）を検証します。
    ///
    /// 責務: 入力順にかかわらず標準有効データが拡張のみデータを上書きし、不在データより拡張のみデータが優先されることを確認します。
    func testDuplicateSystemInputsPriorityOrder() {
        let extendedElectrical = AnalysisHubDomainInputs.SystemInput(
            kind: .electrical,
            hasData: false,
            hasExtendedDataOnly: true,
            extendedSampleCount: 42
        )
        let extendedEngine = AnalysisHubDomainInputs.SystemInput(
            kind: .engine,
            hasData: false,
            hasExtendedDataOnly: true,
            extendedSampleCount: 9
        )
        let result = policy.summarize(
            AnalysisHubDomainInputs(
                totalSessionCount: 2,
                analyzedSessionCount: 2,
                pendingDownloadSessionCount: 0,
                totalDistanceKilometers: 20.0,
                systemInputs: [
                    extendedElectrical,
                    makeSystemInput(.electrical, hasData: true, score: 77.0, samples: 10),
                    makeSystemInput(.engine, hasData: false, score: 50.0, samples: 0),
                    extendedEngine
                ]
            )
        )
        XCTAssertEqual(result.systemCards[4].observationStabilityScore ?? -1, 77.0, accuracy: 1e-9)
        XCTAssertEqual(result.systemCards[4].sampleCount, 10)
        XCTAssertTrue(result.systemCards[0].hasData)
        XCTAssertEqual(result.systemCards[0].sampleCount, 9)
        XCTAssertNil(result.systemCards[0].observationStabilityScore)
    }

    /// 標準 PID でスコア `nil` または NaN 時に拡張専用注記が誤出力されないこと（M-1 回帰）および負値入力クランプを検証します。
    ///
    /// 責務: `hasExtendedDataOnly == false` のままスコア不在となった標準系統で拡張注記が混入しないことと 0 サンプル拡張指定の安全処理を確認します。
    func testStandardPIDNilOrNaNScoreDoesNotEmitExtendedEvidenceNote() {
        let inputs = AnalysisHubDomainInputs(
            totalSessionCount: -1,
            analyzedSessionCount: -2,
            pendingDownloadSessionCount: -3,
            pendingDownloadEstimatedBytes: -4,
            totalDistanceKilometers: 15.0,
            systemInputs: [
                AnalysisHubDomainInputs.SystemInput(
                    kind: .engine,
                    hasData: true,
                    observationStabilityScore: nil,
                    sampleCount: -10,
                    attentionTopicCount: -1,
                    hasExtendedDataOnly: false,
                    extendedSampleCount: -5
                ),
                makeSystemInput(.thermalManagement, hasData: true, score: .nan, samples: 14),
                makeSystemInput(.drivetrain, hasData: true, score: .infinity, samples: 7),
                AnalysisHubDomainInputs.SystemInput(
                    kind: .electrical,
                    hasData: true,
                    observationStabilityScore: 80.0,
                    sampleCount: 0,
                    hasExtendedDataOnly: true,
                    extendedSampleCount: 0
                )
            ],
            maintenanceCareItemCount: -5,
            maintenanceAttentionCount: -6
        )

        let result = policy.summarize(inputs)
        XCTAssertNil(result.overallObservationStabilityScore)
        XCTAssertEqual(result.stabilityTrend, .insufficientData)
        XCTAssertEqual(result.totalSessionCount, 0)
        XCTAssertEqual(result.analyzedSessionCount, 0)
        XCTAssertEqual(result.pendingDownloadSessionCount, 0)
        XCTAssertEqual(result.pendingDownloadEstimatedBytes, 0)
        XCTAssertEqual(result.maintenanceCareItemCount, 0)
        XCTAssertEqual(result.maintenanceAttentionCount, 0)

        XCTAssertTrue(result.systemCards[0].hasData)
        XCTAssertEqual(result.systemCards[0].sampleCount, 0)
        XCTAssertEqual(result.systemCards[0].weightUsed, 0.0, accuracy: 1e-9)
        XCTAssertNil(result.systemCards[0].observationStabilityScore)
        XCTAssertNil(result.systemCards[1].observationStabilityScore)
        XCTAssertNil(result.systemCards[2].observationStabilityScore)
        // サンプル 0 件の hasExtendedDataOnly は空カード扱い
        XCTAssertFalse(result.systemCards[4].hasData)
        // M-1 回帰: 拡張専用注記が出力されないこと
        XCTAssertFalse(result.evidence.limitations.contains { $0.contains("拡張観察データのみ保持する系統") })
    }
}
