import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `ThermalExtendedAnalysisPresentation`（#14 補助熱管理 5 指標＋Tier 2・AT 油温非混入）を検証します。
final class ThermalExtendedAnalysisPresentationTests: XCTestCase {
    /// データ 0 件かつ Capability 不在時は全カード・Tier 2 セクションともに `isVisible == false` となることを検証します。
    ///
    /// 責務: 0 件非表示規約および未観測時の `"--"` 整形・安全検証対象空配列を確認します。
    func testZeroDataAndNoCapabilitiesHideAllThermalExtendedCards() {
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(capabilities: [])
        let pres = ThermalExtendedAnalysisPresentation.build(from: snapshot)

        XCTAssertFalse(pres.hasAnyVisibleSection)
        XCTAssertEqual(pres.metrics.count, 5)
        XCTAssertTrue(pres.visibleMetrics.isEmpty)
        XCTAssertFalse(pres.dynamicMetricsSection.isVisible)
        XCTAssertTrue(pres.dynamicMetricsSection.items.isEmpty)
        XCTAssertTrue(pres.collectValidationTexts().isEmpty)

        for card in pres.metrics {
            XCTAssertFalse(card.isVisible)
            XCTAssertFalse(card.hasData)
            XCTAssertEqual(card.statusKey, "analysis.phase4.badge.unobserved")
            XCTAssertEqual(card.minText, "--")
            XCTAssertEqual(card.medianText, "--")
            XCTAssertEqual(card.p95Text, "--")
            XCTAssertEqual(card.maxText, "--")
            XCTAssertEqual(card.latestText, "--")
            XCTAssertEqual(card.sampleCountText, "--")
        }
    }

    /// Capability 駆動表示：標準 PID `01/3C`（触媒）・`01/7C`（DPF）と共通指標キーによる未観測カード表示を検証します。
    ///
    /// 責務: 対応あり未観測カードのみ `isVisible == true`・`hasData == false` で表示され、非対応カードは非表示になることを確認します。
    func testCapabilityDrivenVisibilityWithoutObservations() {
        let base = AnalysisPresentationTestFixtures.makeSnapshot(capabilities: [(0x01, 0x3C), (0x01, 0x7C)])
        let snapshot = AnalysisWorkspaceSnapshot(
            vehicleID: base.vehicleID, totalVehicleSessionCount: 1, filteredSessionCount: 1, analyzedSessionCount: 1,
            pendingDownloadEstimate: base.pendingDownloadEstimate, appliedFilter: base.appliedFilter,
            oilThermalResolution: base.oilThermalResolution, hubSummary: base.hubSummary,
            engineCombustion: base.engineCombustion, thermalManagement: base.thermalManagement,
            drivetrain: base.drivetrain, drivingBehavior: base.drivingBehavior,
            electricalHealth: base.electricalHealth, environmentAggregate: base.environmentAggregate,
            roadRegulationSummary: base.roadRegulationSummary, maintenanceSummary: base.maintenanceSummary,
            vehicleCapabilities: base.vehicleCapabilities,
            supportedCanonicalMetricKeys: [CanonicalMetricKey.coolingFanDuty.rawValue],
            computedAt: AnalysisPresentationTestFixtures.baseDate
        )

        let pres = ThermalExtendedAnalysisPresentation.build(from: snapshot)
        XCTAssertTrue(pres.hasAnyVisibleSection)
        XCTAssertEqual(pres.metric(for: .catalystTemperatureB1S1)?.isVisible, true)
        XCTAssertEqual(pres.metric(for: .dieselParticulateFilterTemperature)?.isVisible, true)
        XCTAssertEqual(pres.metric(for: .coolingFanDuty)?.isVisible, true)
        XCTAssertEqual(pres.metric(for: .mtDifferentialOilTemperature)?.isVisible, false)
        XCTAssertEqual(pres.metric(for: .intercoolerOutletTemperature)?.isVisible, false)
    }

    /// 全 5 拡張指標（触媒・MT/デフ・IC・DPF・ファン）の表示整形と AT 油温非混入（Tier 2 除外）を検証します。
    ///
    /// 責務: 5 指標統計と定義メタデータ、`21/17`・`at_fluid_temperature`・Tier 1 重複・未検証/独自定義の除外を確認します。
    func testBuildsAllFiveThermalExtendedCardsAndExcludesATFluidFromTier2() throws {
        let snapshot = makeFullThermalExtendedSnapshot()
        let pres = ThermalExtendedAnalysisPresentation.build(from: snapshot)
        XCTAssertEqual(pres.analyzedSessionCount, 3)
        XCTAssertEqual(pres.visibleMetrics.count, 5)

        let catalyst = try XCTUnwrap(pres.metric(for: .catalystTemperatureB1S1))
        XCTAssertEqual(catalyst.medianText, "540.0 °C")
        XCTAssertEqual(catalyst.definitionRevisionText, "rev.2")
        XCTAssertEqual(catalyst.originKindKey, "analysis.inspector.origin.official_admin")
        XCTAssertEqual(pres.metric(for: .mtDifferentialOilTemperature)?.maxText, "94.0 °C")
        XCTAssertEqual(pres.metric(for: .intercoolerOutletTemperature)?.p95Text, "48.0 °C")
        XCTAssertEqual(pres.metric(for: .dieselParticulateFilterTemperature)?.minText, "280.0 °C")
        XCTAssertEqual(pres.metric(for: .coolingFanDuty)?.latestText, "40.0 %")

        // AT 油温（21/17・at_fluid_temperature）・Tier 1 重複・未検証・独自定義はすべて除外され、正当な Tier 2 のみ残る
        XCTAssertTrue(pres.dynamicMetricsSection.isVisible)
        XCTAssertEqual(pres.dynamicMetricsSection.items.map(\.formattedCode), ["01 67"])
        XCTAssertEqual(pres.dynamicMetricsSection.items.first?.definitionRevisionText, "rev.5")
        XCTAssertEqual(pres.dynamicMetricsSection.items.first?.originKindKey, "analysis.inspector.origin.community_approved")

        AnalysisPresentationTestFixtures.assertAllSafe(pres.collectValidationTexts())
    }

    private func makeFullThermalExtendedSnapshot() -> AnalysisWorkspaceSnapshot {
        let reqCat = OBDPIDRequest(service: 0x01, pid: 0x3C)
        let reqDiff = OBDPIDRequest(service: 0x22, pid: 0x10D5, header: 0x7E0)
        let reqIC = OBDPIDRequest(service: 0x22, pid: 0x10D6, header: 0x7E0)
        let reqDPF = OBDPIDRequest(service: 0x01, pid: 0x7C)
        let reqFan = OBDPIDRequest(service: 0x22, pid: 0x10D7, header: 0x7E0)
        let reqExtATFByDef = OBDPIDRequest(service: 0x22, pid: 0x10D9, header: 0x7A3)
        let reqExp = OBDPIDRequest(service: 0x22, pid: 0x10EE, header: 0x7E0)
        let reqValidTier2 = OBDPIDRequest(service: 0x01, pid: 0x67)

        let thermalExt = ThermalExtendedDiagnosticsPolicy.Result(
            analyzedSessionCount: 3,
            catalystTemperatureB1S1: makeObs(.catalystTemperatureB1S1, req: reqCat, min: 320, med: 540, p95: 720, max: 780, latest: 560, unit: "°C"),
            mtDifferentialOilTemperature: makeObs(.mtDifferentialOilTemperature, req: reqDiff, min: 45, med: 72, p95: 88, max: 94, latest: 75, unit: "°C"),
            intercoolerOutletTemperature: makeObs(
                .intercoolerOutletTemperature, req: reqIC, min: 24, med: 36, p95: 48, max: 52, latest: 34, unit: "°C"
            ),
            dieselParticulateFilterTemperature: makeObs(
                .dieselParticulateFilterTemperature, req: reqDPF, min: 280, med: 410, p95: 590, max: 620, latest: 430, unit: "°C"
            ),
            coolingFanDuty: makeObs(.coolingFanDuty, req: reqFan, min: 0, med: 35, p95: 85, max: 95, latest: 40, unit: "%")
        )
        let tier2Summary = CategoryDynamicMetricSummary(
            category: .thermalManagement,
            items: [
                makeDynamicItem(req: OBDPIDRequest(service: 0x21, pid: 0x17), key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3), key: .atFluidTemperature, origin: .officialAdmin),
                makeDynamicItem(req: reqExtATFByDef, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqCat, key: .catalystTemperatureB1S1, origin: .officialAdmin),
                makeDynamicItem(req: reqExp, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x10EF, header: 0x7E0), key: nil, origin: .localCustom),
                makeDynamicItem(req: reqValidTier2, key: nil, origin: .communityApproved, rev: nil)
            ],
            excludedExperimentalOrLocalCount: 2,
            excludedUnclassifiedCount: 1
        )
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            reqCat: makeDef(reqCat, key: .catalystTemperatureB1S1, status: .verified, origin: .officialAdmin, rev: 2),
            reqExtATFByDef: makeDef(reqExtATFByDef, key: .atFluidTemperature, status: .verified, origin: .officialAdmin, rev: 1),
            reqExp: makeDef(reqExp, key: nil, status: .experimental, origin: .officialAdmin, rev: 1),
            reqValidTier2: makeDef(reqValidTier2, key: nil, status: .verified, origin: .communityApproved, rev: 5)
        ]

        let base = AnalysisPresentationTestFixtures.makeSnapshot(capabilities: [])
        return AnalysisWorkspaceSnapshot(
            vehicleID: base.vehicleID, totalVehicleSessionCount: 3, filteredSessionCount: 3, analyzedSessionCount: 3,
            pendingDownloadEstimate: base.pendingDownloadEstimate, appliedFilter: base.appliedFilter,
            oilThermalResolution: base.oilThermalResolution, hubSummary: base.hubSummary,
            engineCombustion: base.engineCombustion, thermalManagement: base.thermalManagement,
            drivetrain: base.drivetrain, drivingBehavior: base.drivingBehavior,
            electricalHealth: base.electricalHealth, environmentAggregate: base.environmentAggregate,
            roadRegulationSummary: base.roadRegulationSummary, maintenanceSummary: base.maintenanceSummary,
            vehicleCapabilities: [], resolvedDefinitions: definitions,
            extendedDiagnostics: AnalysisWorkspaceExtendedSnapshot(
                thermalExtended: thermalExt,
                dynamicMetricsByCategory: [.thermalManagement: tier2Summary]
            ),
            computedAt: AnalysisPresentationTestFixtures.baseDate
        )
    }

    private func makeObs(
        _ kind: ThermalExtendedDiagnosticsPolicy.MetricKind,
        req: OBDPIDRequest,
        min: Double,
        med: Double,
        p95: Double,
        max: Double,
        latest: Double,
        unit: String
    ) -> ThermalExtendedDiagnosticsPolicy.MetricObservation {
        let ev = CalculationEvidenceDescriptor(
            title: kind.titleKey,
            usedPIDs: [.init(request: req, label: kind.titleKey, definitionRevision: 2, masterSource: .bundled)],
            formulaExpression: "stats = robust(samples)", sampleCount: 25,
            limitations: ["実測サンプリング間隔 1.0 s に基づく客観統計です。"]
        )
        return ThermalExtendedDiagnosticsPolicy.MetricObservation(
            kind: kind, canonicalMetricKey: kind.canonicalMetricKey, titleKey: kind.titleKey,
            unit: unit, sampleCount: 25, minValue: min, medianValue: med, p95Value: p95,
            maxValue: max, latestValue: latest, medianGapSeconds: 1.0,
            samplingNote: "実測サンプリング間隔 1.0 s に基づく客観統計です。", evidence: ev
        )
    }

    private func makeDynamicItem(
        req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        origin: OBDPIDOriginKind,
        rev: Int? = 1
    ) -> CategoryDynamicMetricItem {
        let ev = CalculationEvidenceDescriptor(
            title: "analysis.dynamic.thermal", usedPIDs: [.init(request: req, label: "obd.pid.thermal")],
            formulaExpression: "x = raw", sampleCount: 12,
            limitations: ["サンプリング間隔 1.0 s を確認済みです。"]
        )
        return CategoryDynamicMetricItem(
            id: req.formattedCode, request: req, canonicalMetricKey: key, category: .thermalManagement,
            displayName: "analysis.dynamic.thermal", unit: "°C", sampleCount: 12,
            minValue: 60, medianValue: 75, p95Value: 88, maxValue: 92, latestValue: 80,
            medianGapSeconds: 1.0, definitionRevision: rev, originKind: origin, evidence: ev
        )
    }

    private func makeDef(
        _ req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        status: OBDPIDVerificationStatus,
        origin: OBDPIDOriginKind,
        rev: Int
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: req.service, pid: req.pid, header: req.header,
            vehicleModelCode: req.header == nil ? nil : "ZD8",
            canonicalMetricKey: key?.rawValue, nameKey: "obd.pid.thermal",
            requiredByteCount: 2, formula: "A-40", unit: "°C",
            minimumValue: -40, maximumValue: 215, verificationStatus: status,
            masterSource: .bundled, sourceURI: "t://thm", revision: rev, originKind: origin
        )
    }
}
