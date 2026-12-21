import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleConditionSummaryPresentation` 群・5系統折りたたみ・チャート・環境要約・ロケール解決を検証します。
@MainActor
final class VehicleConditionSummaryPresentationTests: XCTestCase {
    /// 動的 5 系統折りたたみ行（Primary 最大 3 件・Secondary 展開・未取得透明表示・方向/継続性キー）を検証します。
    ///
    /// 責務: 固定表示順・3件上限分割・空系統メッセージ・未取得基準 PID と方向/継続性バッジキーの写像を確認します。
    func testSystemSectionsOrderPrimaryMaxThreeSecondaryAndMissingBaseline() throws {
        let profile = makeRichProfile(
            drivetrainMetrics: [
                makeMetric(request: OBDPIDRequest(service: 0x01, pid: 0x0C), isPrimary: true, deviation: 2.2, persistence: .persistent, status: .compared),
                makeMetric(request: OBDPIDRequest(service: 0x01, pid: 0x0D), isPrimary: true, deviation: -1.8, persistence: .singleSession, status: .compared),
                makeMetric(request: OBDPIDRequest(service: 0x01, pid: 0x04), isPrimary: true, deviation: 0.4, persistence: .singleSession, status: .compared),
                makeMetric(
                    request: OBDPIDRequest(service: 0x01, pid: 0x11), isPrimary: false,
                    deviation: nil, persistence: .insufficientData, status: .insufficientData
                ),
                makeMetric(
                    request: OBDPIDRequest(service: 0x01, pid: 0x43), isPrimary: false,
                    deviation: .nan, persistence: .insufficientData, status: .insufficientData
                )
            ],
            drivetrainTrend: VehicleTelemetryTrendComparison.SystemComparison(
                system: .drivetrainLoadThrottle, status: .compared, comparedMetricCount: 3,
                maxAbsoluteDeviation: 2.2, dominantDirection: .higher, persistence: .persistent, metricComparisons: []
            )
        )

        let sections = VehicleConditionSystemSection.buildAll(from: profile)

        XCTAssertEqual(sections.map(\.system), [
            .thermalManagement, .intakeCombustionIgnition, .drivetrainLoadThrottle, .powerAndEnvironment, .diagnosticsAndRuntime
        ])

        let drivetrain = try XCTUnwrap(sections.first { $0.system == .drivetrainLoadThrottle })
        XCTAssertEqual(drivetrain.primaryRows.count, 3)
        XCTAssertEqual(drivetrain.secondaryRows.count, 2)
        XCTAssertTrue(drivetrain.hasSecondaryRows)
        XCTAssertNil(drivetrain.emptyMessageKey)
        XCTAssertEqual(drivetrain.symbolName, "gauge.with.dots.needle.67percent")
        XCTAssertEqual(drivetrain.trendBadgeKey, "analysis.condition.trend.direction.higher")
        XCTAssertEqual(drivetrain.primaryRows[0].directionKey, "analysis.condition.trend.direction.higher")
        XCTAssertEqual(drivetrain.primaryRows[0].persistenceKey, "analysis.condition.persistence.persistent")
        XCTAssertEqual(drivetrain.primaryRows[1].directionKey, "analysis.condition.trend.direction.lower")
        XCTAssertEqual(drivetrain.primaryRows[2].directionKey, "analysis.condition.trend.direction.neutral")
        XCTAssertEqual(drivetrain.secondaryRows[0].directionKey, "analysis.condition.trend.direction.insufficientData")
        XCTAssertEqual(drivetrain.secondaryRows[1].directionKey, "analysis.condition.trend.direction.insufficientData")

        let thermal = try XCTUnwrap(sections.first { $0.system == .thermalManagement })
        XCTAssertFalse(thermal.hasSecondaryRows)
        XCTAssertEqual(thermal.emptyMessageKey, "analysis.condition.system.empty_observed")
        XCTAssertEqual(thermal.coverageStatus, .insufficientData)
        XCTAssertEqual(thermal.trendBadgeKey, "analysis.condition.trend.status.insufficient_data")
        XCTAssertEqual(thermal.missingBaselinePIDs.map(\.nameKey), [
            "obd.pid.01.05.name", "obd.pid.01.5C.name", "obd.pid.01.3C.name"
        ])
        XCTAssertEqual(VehicleConditionSystemSection.symbolName(for: .intakeCombustionIgnition), "wind")
        XCTAssertEqual(VehicleConditionSystemSection.symbolName(for: .powerAndEnvironment), "bolt.12")
        XCTAssertEqual(VehicleConditionSystemSection.symbolName(for: .diagnosticsAndRuntime), "wrench.and.screwdriver")
    }

    /// 横断トレンドチャートデータの時系列生成・非 0 埋め・ピーク系統・縦軸範囲・凡例を検証します。
    ///
    /// 責務: 比較不能点が `nil` のまま保持され、最大偏差系統（同点時表示順優先）と軸上余白・凡例が算出されることを確認します。
    func testTrendChartDataBuildsPointsAxisDomainPeakSystemAndLegend() throws {
        let emptyComparison = makeTrendComparison(sessionPoints: [])
        let emptyChart = VehicleConditionTrendChartData.build(from: emptyComparison)
        XCTAssertFalse(emptyChart.hasComparablePoints)
        XCTAssertEqual(emptyChart.emptyMessageKey, "analysis.condition.chart.empty_comparable")
        XCTAssertEqual(emptyChart.yAxisDomain, 0.0...3.0)
        XCTAssertEqual(emptyChart.legendItems.count, 7)
        XCTAssertEqual(emptyChart.legendItems[0].tone, .primaryAccent)
        XCTAssertEqual(emptyChart.legendItems[1].tone, .attentionPeak)
        XCTAssertTrue(emptyChart.legendItems.dropFirst(2).allSatisfy { $0.tone == .neutral })

        let p1 = VehicleTelemetryTrendComparison.SessionPoint(
            sessionID: ConnectionSessionID(), startedAt: Date(timeIntervalSince1970: 1_000),
            isInterrupted: false, systemMaxDeviations: [:], overallChangeScore: nil
        )
        let p2 = VehicleTelemetryTrendComparison.SessionPoint(
            sessionID: ConnectionSessionID(), startedAt: Date(timeIntervalSince1970: 2_000),
            isInterrupted: true,
            systemMaxDeviations: [.thermalManagement: 2.5, .intakeCombustionIgnition: 2.5, .drivetrainLoadThrottle: 1.0],
            overallChangeScore: 3.4
        )
        let chart = VehicleConditionTrendChartData.build(from: makeTrendComparison(sessionPoints: [p1, p2]))

        XCTAssertTrue(chart.hasComparablePoints)
        XCTAssertNil(chart.emptyMessageKey)
        XCTAssertNil(chart.points[0].overallChangeScore)
        XCTAssertNil(chart.points[0].peakSystem)
        XCTAssertTrue(chart.points[1].isInterrupted)
        XCTAssertEqual(chart.points[1].peakSystem, .thermalManagement)
        XCTAssertEqual(chart.points[1].overallChangeScore, 3.4)
        XCTAssertEqual(chart.yAxisDomain.lowerBound, 0.0)
        XCTAssertEqual(chart.yAxisDomain.upperBound, 4.0)
    }

    /// 環境条件フィルタ別の 1〜2 行環境サマリー生成と欠測パターン分岐を検証します。
    ///
    /// 責務: 未取得・全環境・ドライ・雨天強風の各ヘッドラインと、気温/風速/降雨の有無に応じた 2 行目詳細を確認します。
    func testEnvironmentSummaryBuildsOneToTwoLineMessagesAcrossFilters() {
        let emptyAgg = VehiclePerformanceProfile.EnvironmentAggregate(
            availableSnapshotSessionCount: 0, dryAndCalmSessionCount: 0, rainOrStrongWindSessionCount: 0,
            averageTemperatureCelsius: nil, maxWindSpeedMetersPerSecond: nil, rainySessionCount: 0
        )
        let emptySummary = VehicleConditionEnvironmentSummary.build(from: emptyAgg, selectedFilter: .all)
        XCTAssertEqual(emptySummary.headline.key, "analysis.condition.environment.summary.unavailable")
        XCTAssertNil(emptySummary.detail)
        XCTAssertEqual(emptySummary.filterOptions, EnvironmentConditionFilter.allCases)

        let fullAgg = VehiclePerformanceProfile.EnvironmentAggregate(
            availableSnapshotSessionCount: 3, dryAndCalmSessionCount: 2, rainOrStrongWindSessionCount: 1,
            averageTemperatureCelsius: 21.4, maxWindSpeedMetersPerSecond: 9.2, rainySessionCount: 1
        )
        let allSummary = VehicleConditionEnvironmentSummary.build(from: fullAgg, selectedFilter: .all)
        XCTAssertEqual(allSummary.headline.key, "analysis.condition.environment.summary.all")
        XCTAssertEqual(allSummary.headline.arguments, [.int(2), .int(1)])
        XCTAssertEqual(allSummary.detail?.key, "analysis.condition.environment.summary.detail.full")
        XCTAssertEqual(allSummary.detail?.arguments, [.double(21.4, fractionDigits: 1), .double(9.2, fractionDigits: 1), .int(1)])

        let dryActive = VehicleConditionEnvironmentSummary.build(from: fullAgg, selectedFilter: .dryAndCalm)
        XCTAssertEqual(dryActive.headline.key, "analysis.condition.environment.summary.dry_active")
        XCTAssertEqual(dryActive.headline.arguments, [.int(2), .int(3)])

        let rainActive = VehicleConditionEnvironmentSummary.build(from: fullAgg, selectedFilter: .rainOrStrongWind)
        XCTAssertEqual(rainActive.headline.key, "analysis.condition.environment.summary.rain_wind_active")
        XCTAssertEqual(rainActive.headline.arguments, [.int(1), .int(3)])

        let tempOnlyAgg = VehiclePerformanceProfile.EnvironmentAggregate(
            availableSnapshotSessionCount: 1, dryAndCalmSessionCount: 0, rainOrStrongWindSessionCount: 1,
            averageTemperatureCelsius: 15.0, maxWindSpeedMetersPerSecond: nil, rainySessionCount: 0
        )
        let tempOnly = VehicleConditionEnvironmentSummary.build(from: tempOnlyAgg, selectedFilter: .dryAndCalm)
        XCTAssertEqual(tempOnly.headline.key, "analysis.condition.environment.summary.dry_empty")
        XCTAssertEqual(tempOnly.detail?.key, "analysis.condition.environment.summary.detail.temperature_only")

        let windOnlyAgg = VehiclePerformanceProfile.EnvironmentAggregate(
            availableSnapshotSessionCount: 1, dryAndCalmSessionCount: 1, rainOrStrongWindSessionCount: 0,
            averageTemperatureCelsius: .nan, maxWindSpeedMetersPerSecond: 4.5, rainySessionCount: 0
        )
        let windOnly = VehicleConditionEnvironmentSummary.build(from: windOnlyAgg, selectedFilter: .rainOrStrongWind)
        XCTAssertEqual(windOnly.headline.key, "analysis.condition.environment.summary.rain_wind_empty")
        XCTAssertEqual(windOnly.detail?.key, "analysis.condition.environment.summary.detail.wind_only")

        let rainOnlyAgg = VehiclePerformanceProfile.EnvironmentAggregate(
            availableSnapshotSessionCount: 1, dryAndCalmSessionCount: 0, rainOrStrongWindSessionCount: 1,
            averageTemperatureCelsius: nil, maxWindSpeedMetersPerSecond: nil, rainySessionCount: 1
        )
        XCTAssertEqual(
            VehicleConditionEnvironmentSummary.build(from: rainOnlyAgg, selectedFilter: .all).detail?.key,
            "analysis.condition.environment.summary.detail.rain_only"
        )

        let noDetailAgg = VehiclePerformanceProfile.EnvironmentAggregate(
            availableSnapshotSessionCount: 1, dryAndCalmSessionCount: 1, rainOrStrongWindSessionCount: 0,
            averageTemperatureCelsius: nil, maxWindSpeedMetersPerSecond: nil, rainySessionCount: 0
        )
        XCTAssertNil(VehicleConditionEnvironmentSummary.build(from: noDetailAgg, selectedFilter: .all).detail)
    }

    /// ヘッダー・比較要約・信頼度境界・5 種透明注記・整備行・AI 非利用理由キーを検証します。
    ///
    /// 責務: `VehicleConditionSummaryPresentation.build(from:)` の全サブモデル変換と境界値分岐を確認します。
    func testHeaderComparisonNotesConfidenceAndMaintenanceMapping() {
        XCTAssertEqual(VehicleConditionSummaryPresentation.confidenceBadgeKey(for: 0.75), "analysis.condition.confidence.high")
        XCTAssertEqual(VehicleConditionSummaryPresentation.confidenceBadgeKey(for: 0.749), "analysis.condition.confidence.moderate")
        XCTAssertEqual(VehicleConditionSummaryPresentation.confidenceBadgeKey(for: 0.40), "analysis.condition.confidence.moderate")
        XCTAssertEqual(VehicleConditionSummaryPresentation.confidenceBadgeKey(for: 0.399), "analysis.condition.confidence.low")
        XCTAssertEqual(VehicleConditionSummaryPresentation.confidenceBadgeKey(for: .nan), "analysis.condition.confidence.low")

        for reason in [
            SessionAnalysisNarrativeUnavailableReason.unsupportedHardware,
            .appleIntelligenceDisabled, .modelNotReady, .generationFailed, .cancelled
        ] {
            XCTAssertEqual(
                VehicleConditionSummaryPresentation.narrativeUnavailableKey(for: reason),
                reason.localizationKey
            )
        }

        let profile = makeRichProfile(
            status: .insufficientData,
            excludedRemovedRawCount: 2,
            excludedOutOfRangeCount: 4,
            dataConfidence: 0.25,
            notes: [
                .incompleteSessionsExcluded(1),
                .removedRawSessionsExcluded(2),
                .interruptedSessionsIncluded(3),
                .insufficientReferenceSessions(current: 1, required: 3),
                .recentHeavyMaintenanceRecorded(daysAgo: 5)
            ],
            maintenance: [
                VehiclePerformanceProfile.SafeMaintenanceSummary(
                    performedAt: Date(timeIntervalSince1970: 5_000),
                    odometerKilometers: 42_000,
                    kind: .heavy,
                    workTypes: MaintenanceWorkType.allCases,
                    isDamageReport: true,
                    daysSincePerformed: 5
                )
            ]
        )

        let presentation = VehicleConditionSummaryPresentation.build(from: profile)

        XCTAssertEqual(presentation.header.powertrainKey, "garage.powertrain.combustion")
        XCTAssertEqual(presentation.header.energySourceKeys, ["analysis.condition.energy_source.gasolinePremium"])
        XCTAssertEqual(presentation.header.modelYear, 2024)
        XCTAssertEqual(presentation.header.locallyMissingNotice?.key, "analysis.condition.notice.removed_raw_excluded")
        XCTAssertEqual(presentation.header.referenceGenerationMessage.key, "analysis.condition.reference.insufficient")
        XCTAssertEqual(presentation.comparisonSummary.statusKey, "analysis.condition.comparison.status.insufficient_data")
        XCTAssertEqual(presentation.comparisonSummary.insufficientDataMessage?.key, "analysis.condition.comparison.insufficient_detail")
        XCTAssertEqual(presentation.comparisonSummary.excludedOutOfRangeMessage?.key, "analysis.condition.notice.out_of_range_excluded")
        XCTAssertEqual(presentation.comparisonSummary.notes.map(\.key), [
            "analysis.condition.notice.incomplete_excluded",
            "analysis.condition.notice.removed_raw_excluded",
            "analysis.condition.notice.interrupted_included",
            "analysis.condition.notice.insufficient_reference",
            "analysis.condition.notice.recent_heavy_maintenance"
        ])
        XCTAssertEqual(presentation.maintenanceItems.first?.kindKey, "analysis.condition.maintenance.kind.heavy")
        XCTAssertEqual(presentation.maintenanceItems.first?.isDamageReport, true)
        XCTAssertEqual(presentation.maintenanceItems.first?.workTypeKeys, [
            "maintenance.work_type.periodic_replacement",
            "maintenance.work_type.inspection",
            "maintenance.work_type.part_replacement",
            "maintenance.work_type.unit_swap",
            "maintenance.work_type.overhaul",
            "maintenance.work_type.installation",
            "maintenance.work_type.troubleshooting"
        ])

        let comparedProfile = makeRichProfile(status: .compared, dataConfidence: 0.85)
        let comparedPresentation = VehicleConditionSummaryPresentation.build(from: comparedProfile)
        XCTAssertEqual(comparedPresentation.header.referenceGenerationMessage.key, "analysis.condition.reference.compared")
        XCTAssertEqual(comparedPresentation.comparisonSummary.statusKey, "analysis.condition.comparison.status.compared")
        XCTAssertNil(comparedPresentation.comparisonSummary.insufficientDataMessage)
        XCTAssertNil(comparedPresentation.header.locallyMissingNotice)
        XCTAssertNil(comparedPresentation.comparisonSummary.excludedOutOfRangeMessage)
    }

    /// `VehicleConditionLocalizedMessage.resolve(locale:bundle:)` のアプリ内ロケール（`ja` / `en`）切り替え追従を検証します。
    ///
    /// 責務: 引数なし・整数引数・浮動小数点数引数・入れ子キー引数が指定ロケールの文言へ正しく展開されることを確認します。
    func testLocalizedMessageResolveFollowsJaAndEnLocales() {
        let ja = Locale(identifier: "ja")
        let en = Locale(identifier: "en")

        let plain = VehicleConditionLocalizedMessage(key: "analysis.condition.environment.summary.unavailable")
        XCTAssertEqual(plain.resolve(locale: ja, bundle: .main), "この車両のセッションには保存済みの気象環境データがありません。")
        XCTAssertEqual(plain.resolve(locale: en, bundle: .main), "No saved weather environment snapshots are available for this vehicle's sessions.")

        let intFormatted = VehicleConditionLocalizedMessage(
            key: "analysis.condition.environment.summary.all",
            arguments: [.int(3), .int(1)]
        )
        XCTAssertEqual(intFormatted.resolve(locale: ja, bundle: .main), "全環境（ドライ・穏やか 3 件／雨天・強風含む 1 件）")
        XCTAssertEqual(intFormatted.resolve(locale: en, bundle: .main), "All conditions (3 dry & calm · 1 rain or strong wind)")

        let doubleFormatted = VehicleConditionLocalizedMessage(
            key: "analysis.condition.environment.summary.detail.full",
            arguments: [.double(22.5, fractionDigits: 1), .double(7.2, fractionDigits: 1), .int(2)]
        )
        XCTAssertEqual(doubleFormatted.resolve(locale: ja, bundle: .main), "平均気温 22.5°C · 最大風速 7.2 m/s · 降雨あり 2 件")
        XCTAssertEqual(doubleFormatted.resolve(locale: en, bundle: .main), "Avg temp 22.5°C · Max wind 7.2 m/s · Rain in 2 session(s)")

        let nested = VehicleConditionLocalizedMessage(
            key: "%@",
            arguments: [.localizedKey("analysis.condition.confidence.high")]
        )
        XCTAssertEqual(nested.resolve(locale: ja, bundle: .main), "信頼度: 高")
        XCTAssertEqual(nested.resolve(locale: en, bundle: .main), "Confidence: High")
    }

    private func makeRichProfile(
        status: VehicleTelemetryTrendComparison.Status = .compared,
        excludedRemovedRawCount: Int = 0,
        excludedOutOfRangeCount: Int = 0,
        dataConfidence: Double = 0.8,
        drivetrainMetrics: [VehiclePerformanceProfile.AccumulatedMetricSummary] = [],
        drivetrainTrend: VehicleTelemetryTrendComparison.SystemComparison? = nil,
        notes: [VehiclePerformanceProfile.ReferenceNote] = [],
        maintenance: [VehiclePerformanceProfile.SafeMaintenanceSummary] = []
    ) -> VehiclePerformanceProfile {
        let systemProfiles = TelemetryObservationSystem.allCases.sorted { $0.displayOrder < $1.displayOrder }.map { sys in
            let isDrivetrain = sys == .drivetrainLoadThrottle
            let metrics = isDrivetrain ? drivetrainMetrics : []
            let primary = metrics.filter(\.isPrimary)
            let secondary = metrics.filter { !$0.isPrimary }
            let observed = Set(metrics.map(\.request))
            let missing = sys.baselineExpectedRequests.filter { !observed.contains($0) }
            let coverage = SystemTelemetryCoverage(
                system: sys,
                observedPIDCount: metrics.count,
                baselineExpectedPIDCount: sys.baselineExpectedRequests.count,
                missingBaselinePIDs: missing,
                totalSampleCount: metrics.reduce(0) { $0 + $1.totalSampleCount },
                excludedOutOfRangeCount: isDrivetrain ? excludedOutOfRangeCount : 0
            )
            let defaultTrend = VehicleTelemetryTrendComparison.SystemComparison(
                system: sys, status: .insufficientData, comparedMetricCount: 0,
                maxAbsoluteDeviation: nil, dominantDirection: .insufficientData,
                persistence: .insufficientData, metricComparisons: []
            )
            return VehiclePerformanceProfile.SystemProfile(
                system: sys,
                primaryMetrics: primary,
                secondaryMetrics: secondary,
                coverage: coverage,
                trendComparison: isDrivetrain ? (drivetrainTrend ?? defaultTrend) : defaultTrend
            )
        }
        return VehiclePerformanceProfile(
            vehicleID: VehicleID(),
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            modelYear: 2024,
            appliedFilter: .all,
            analyzedSessionCount: 4,
            totalSessionCount: 4 + excludedRemovedRawCount,
            excludedIncompleteSessionCount: 0,
            excludedRemovedRawSessionCount: excludedRemovedRawCount,
            excludedNoValidSampleSessionCount: 0,
            interruptedIncludedSessionCount: 0,
            systemProfiles: systemProfiles,
            overallCoverage: TelemetryObservationCoverage(systemCoverages: systemProfiles.map(\.coverage)),
            trendComparison: makeTrendComparison(status: status, dataConfidence: dataConfidence, sessionPoints: []),
            environmentAggregate: VehiclePerformanceProfile.EnvironmentAggregate(
                availableSnapshotSessionCount: 0, dryAndCalmSessionCount: 0, rainOrStrongWindSessionCount: 0,
                averageTemperatureCelsius: nil, maxWindSpeedMetersPerSecond: nil, rainySessionCount: 0
            ),
            recentMaintenanceEvents: maintenance,
            referenceNotes: notes
        )
    }

    private func makeMetric(
        request: OBDPIDRequest,
        isPrimary: Bool,
        deviation: Double?,
        persistence: VehicleTelemetryTrendComparison.Persistence,
        status: VehicleTelemetryTrendComparison.Status
    ) -> VehiclePerformanceProfile.AccumulatedMetricSummary {
        let comparison = VehicleTelemetryTrendComparison.MetricComparison(
            request: request, system: .drivetrainLoadThrottle, nameKey: "obd.pid.01.0C.name", unit: "rpm",
            referenceSessionCount: 3, referenceMedian: 1_000, referenceIQR: 100, referenceMAD: 50,
            targetMedian: 1_200, robustDeviation: deviation, persistence: persistence, status: status
        )
        return VehiclePerformanceProfile.AccumulatedMetricSummary(
            request: request, system: .drivetrainLoadThrottle, nameKey: "obd.pid.01.0C.name", unit: "rpm",
            isPrimary: isPrimary, observedSessionCount: 4, totalSampleCount: 20,
            accumulatedMedian: 1_050, accumulatedP95: 2_500, minimumValue: 700, maximumValue: 3_000,
            latestSessionMedian: 1_200, trendComparison: comparison
        )
    }

    private func makeTrendComparison(
        status: VehicleTelemetryTrendComparison.Status = .compared,
        dataConfidence: Double = 0.8,
        sessionPoints: [VehicleTelemetryTrendComparison.SessionPoint]
    ) -> VehicleTelemetryTrendComparison {
        VehicleTelemetryTrendComparison(
            vehicleID: VehicleID(), appliedFilter: .all, status: status, minimumReferenceSessionCount: 3,
            totalInputSessionCount: 4, eligibleSessionCount: 4, referenceSessionCount: status == .compared ? 3 : 1,
            excludedIncompleteSessionCount: 0, excludedRemovedRawSessionCount: 0,
            excludedNoValidSampleSessionCount: 0, excludedByEnvironmentFilterCount: 0,
            interruptedIncludedSessionCount: 0, targetSessionID: ConnectionSessionID(),
            targetSessionDate: Date(timeIntervalSince1970: 2_000),
            overallChangeScore: status == .compared ? 1.8 : nil,
            persistence: status == .compared ? .singleSession : .insufficientData,
            dataConfidence: dataConfidence, systemComparisons: [], sessionPoints: sessionPoints
        )
    }
}
