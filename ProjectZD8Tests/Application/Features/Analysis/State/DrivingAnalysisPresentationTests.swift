import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `DrivingAnalysisPresentation`（#16 走行・ドライビング詳細）のシビアコンディション・燃費分解・交通規制・天候表示を検証します。
final class DrivingAnalysisPresentationTests: XCTestCase {
    /// 正常系：シビアコンディション 5 観点・理論燃費ウォーターフォール・運転スタイル・交通規制（`.removed` 除外注記）・天候サマリーを検証します。
    ///
    /// 責務: 5 セクションすべての数値整形・`ⓘ` 根拠・交通規制順守率・安全表現を確認します。
    func testBuildsFullDrivingPresentationWithWaterfallAndRoadRegulation() {
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            filter: AnalysisWorkspaceFilter(period: .last30Days, weather: .dryAndClear, isWeatherCorrectionEnabled: true)
        )

        let presentation = DrivingAnalysisPresentation.build(from: snapshot)

        XCTAssertEqual(presentation.sessionCount, 4)
        XCTAssertEqual(presentation.totalDistanceText, "120.5 km")
        XCTAssertEqual(presentation.weatherContext.appliedPeriod, .last30Days)
        XCTAssertEqual(presentation.weatherContext.appliedWeatherFilter, .dryAndClear)
        XCTAssertEqual(presentation.weatherContext.averageTemperatureText, "21.5 °C")
        XCTAssertEqual(presentation.weatherContext.averagePressureText, "1013 hPa")
        XCTAssertEqual(presentation.weatherContext.dominantConditionSymbolName, "sun.max")

        XCTAssertEqual(presentation.severeConditionSection.items.count, 5)
        XCTAssertEqual(presentation.severeConditionSection.compositePercentText, "23.0 %")
        XCTAssertEqual(presentation.severeConditionSection.totalElevationGainText, "420 m")
        XCTAssertTrue(presentation.severeConditionSection.items.allSatisfy(\.isAvailable))

        XCTAssertTrue(presentation.fuelWaterfallSection.isVisible)
        XCTAssertTrue(presentation.fuelWaterfallSection.hasData)
        XCTAssertEqual(presentation.fuelWaterfallSection.baseTheoreticalText, "14.8 km/L")
        XCTAssertEqual(presentation.fuelWaterfallSection.actualTheoreticalText, "12.1 km/L")
        XCTAssertEqual(presentation.fuelWaterfallSection.steps.map(\.formattedValueText), [
            "14.8 km/L", "-1.1 km/L", "-0.9 km/L", "-0.7 km/L", "12.1 km/L"
        ])
        XCTAssertTrue(presentation.fuelWaterfallSection.assumptionNoticeKeys.isEmpty)

        XCTAssertEqual(presentation.drivingStyleSection.harshAccelerationCount, 4)
        XCTAssertEqual(presentation.drivingStyleSection.steadyCruisePercentText, "42.0 %")

        XCTAssertTrue(presentation.roadRegulationSection.hasActiveDatasets)
        XCTAssertEqual(presentation.roadRegulationSection.excludedRemovedSessionCount, 2)
        XCTAssertEqual(
            presentation.roadRegulationSection.excludedRemovedNoticeKey,
            "analysis.driving.road_regulation.excluded_removed_notice"
        )
        XCTAssertEqual(presentation.roadRegulationSection.speedLimitComplianceText, "95.0 %")
        XCTAssertEqual(presentation.roadRegulationSection.stopComplianceText, "100.0 %")

        verifyCatalogAndSafety(presentation)
    }

    /// 燃料 PID 非対応時のウォーターフォール非表示、および仮定条件注記・`.removed` 0 件時の注記非表示を検証します。
    ///
    /// 責務: `01/10` / `01/5E` 非対応車両でウォーターフォールが非表示になり、`.removed` 0 件時に除外注記が `nil` になることを確認します。
    func testCapabilityHidingAndEmptyBoundaries() {
        let drivingNoWaterfall = AnalysisPresentationTestFixtures.makeDrivingResult(hasWaterfall: false)
        let roadRegNoRemoved = AnalysisPresentationTestFixtures.makeRoadRegulationSummary(excludedRemoved: 0)
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            capabilities: [(0x01, 0x0C), (0x01, 0x0D)],
            driving: drivingNoWaterfall,
            roadRegulation: roadRegNoRemoved
        )

        let presentation = DrivingAnalysisPresentation.build(from: snapshot)

        XCTAssertFalse(presentation.fuelWaterfallSection.isVisible)
        XCTAssertFalse(presentation.fuelWaterfallSection.hasData)
        XCTAssertNil(presentation.fuelWaterfallSection.inspector)
        XCTAssertNil(presentation.roadRegulationSection.excludedRemovedNoticeKey)
        verifyCatalogAndSafety(presentation)
    }

    /// `λ=1.0` 仮定・標高不在・気象不在時のウォーターフォール透明注記生成を検証します。
    ///
    /// 責務: 仮定条件ごとに適切なローカライズキーが `assumptionNoticeKeys` へ積まれることを確認します。
    func testFuelWaterfallAssumptionNoticesWhenAuxiliaryDataMissing() {
        let waterfall = FuelEconomyWaterfallResult(
            baseTheoreticalKmPerL: 13.0,
            actualTheoreticalKmPerL: 12.2,
            gradeImpactKmPerL: 0,
            weatherAeroImpactKmPerL: 0,
            coldAndIdleImpactKmPerL: -0.8,
            totalDistanceKilometers: 30,
            totalFuelConsumedLiters: 2.46,
            usedMeasuredEquivalenceRatio: false,
            usedElevationData: false,
            usedWeatherData: false,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.driving.fuel_waterfall.evidence.title",
                formulaExpression: "fuel_g_s = MAF / (14.7 * lambda)",
                sampleCount: 30
            )
        )
        let baseDriving = AnalysisPresentationTestFixtures.makeDrivingResult(hasWaterfall: false)
        let driving = DrivingBehaviorAnalysisResult(
            sessionCount: baseDriving.sessionCount,
            totalDistanceKilometers: baseDriving.totalDistanceKilometers,
            totalDurationSeconds: baseDriving.totalDurationSeconds,
            severeConditionBreakdown: baseDriving.severeConditionBreakdown,
            fuelEconomyWaterfall: waterfall,
            drivingStyle: baseDriving.drivingStyle
        )
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(driving: driving)

        let presentation = DrivingAnalysisPresentation.build(from: snapshot)

        XCTAssertEqual(presentation.fuelWaterfallSection.assumptionNoticeKeys, [
            "analysis.driving.fuel_waterfall.notice.lambda_assumed",
            "analysis.driving.fuel_waterfall.notice.no_elevation",
            "analysis.driving.fuel_waterfall.notice.no_weather"
        ])
        verifyCatalogAndSafety(presentation)
    }

    /// 悪天候と極端気温が同一セッションで重複してもシビアコンディション補足件数が母数を超えないことを検証します。
    ///
    /// 責務: `adverseWeatherOrExtremeTempRatio` から和集合件数が算出され、`"2 / 1"` のような矛盾表示が起きないことを確認します。
    func testSevereWeatherDetailTextUsesUnionCountWithoutExceedingEligibleSessions() {
        let evidence = CalculationEvidenceDescriptor(
            title: "analysis.driving.severe.evidence.title",
            formulaExpression: "SevereComposite = ...",
            sampleCount: 1
        )
        let overlapBreakdown = SevereConditionBreakdown(
            shortTripRatio: 0.0,
            shortTripCount: 0,
            eligibleDistanceSessionCount: 1,
            lowSpeedRatio: 0.0,
            lowSpeedDurationSeconds: 0,
            highRPMOrLoadRatio: 0.0,
            highRPMRatio: 0.0,
            highLoadRatio: 0.0,
            uphillMountainRatio: nil,
            totalElevationGainMeters: 0,
            adverseWeatherOrExtremeTempRatio: 1.0,
            adverseWeatherSessionCount: 1,
            extremeTemperatureSessionCount: 1,
            eligibleWeatherSessionCount: 1,
            compositeSevereConditionRatio: 1.0,
            evidence: evidence
        )
        let partialOverlapBreakdown = SevereConditionBreakdown(
            shortTripRatio: 0.0,
            shortTripCount: 0,
            eligibleDistanceSessionCount: 3,
            lowSpeedRatio: 0.0,
            lowSpeedDurationSeconds: 0,
            highRPMOrLoadRatio: 0.0,
            highRPMRatio: 0.0,
            highLoadRatio: 0.0,
            uphillMountainRatio: nil,
            totalElevationGainMeters: 0,
            adverseWeatherOrExtremeTempRatio: 2.0 / 3.0,
            adverseWeatherSessionCount: 2,
            extremeTemperatureSessionCount: 2,
            eligibleWeatherSessionCount: 3,
            compositeSevereConditionRatio: 0.5,
            evidence: evidence
        )

        let overlapSection = DrivingAnalysisPresentation.buildSevereConditionSection(overlapBreakdown)
        let overlapItem = overlapSection.items.first { $0.id == .adverseWeatherOrExtremeTemp }
        XCTAssertEqual(overlapItem?.percentText, "100.0 %")
        XCTAssertEqual(overlapItem?.detailText, "1 / 1")

        let partialSection = DrivingAnalysisPresentation.buildSevereConditionSection(partialOverlapBreakdown)
        let partialItem = partialSection.items.first { $0.id == .adverseWeatherOrExtremeTemp }
        XCTAssertEqual(partialItem?.percentText, "66.7 %")
        XCTAssertEqual(partialItem?.detailText, "2 / 3")
    }

    private func verifyCatalogAndSafety(_ presentation: DrivingAnalysisPresentation) {
        var keys = [
            presentation.weatherContext.appliedPeriodKey,
            presentation.weatherContext.appliedWeatherFilterKey,
            presentation.severeConditionSection.inspector.titleKey,
            presentation.drivingStyleSection.inspector.titleKey,
            presentation.roadRegulationSection.inspector.titleKey
        ]
        keys.append(contentsOf: presentation.severeConditionSection.items.map(\.titleKey))
        if let notice = presentation.roadRegulationSection.excludedRemovedNoticeKey {
            keys.append(notice)
        }
        keys.append(contentsOf: presentation.fuelWaterfallSection.steps.map(\.titleKey))
        keys.append(contentsOf: presentation.fuelWaterfallSection.assumptionNoticeKeys)
        if let inspector = presentation.fuelWaterfallSection.inspector {
            keys.append(inspector.titleKey)
        }

        var texts: [String] = []
        for key in keys {
            let ja = AnalysisPresentationTextCatalog.text(for: key, language: .ja)
            let en = AnalysisPresentationTextCatalog.text(for: key, language: .en)
            XCTAssertNotNil(ja, "未登録キー(ja): \(key)")
            XCTAssertNotNil(en, "未登録キー(en): \(key)")
            texts.append(contentsOf: [ja ?? "", en ?? ""])
        }
        texts.append(contentsOf: presentation.severeConditionSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.drivingStyleSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.roadRegulationSection.inspector.collectValidationTexts())
        if let inspector = presentation.fuelWaterfallSection.inspector {
            texts.append(contentsOf: inspector.collectValidationTexts())
        }
        AnalysisPresentationTestFixtures.assertAllSafe(texts)
    }
}
