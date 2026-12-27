import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `EngineExtendedAnalysisPresentation`（#13 Tier 1 拡張＋Tier 2 動的指標）の整形・非表示・安全表現を検証します。
final class EngineExtendedAnalysisPresentationTests: XCTestCase {
    /// データ 0 件かつ Capability 不在時は全拡張セクションが `isVisible == false` となることを検証します。
    ///
    /// 責務: VVT・ノック・ラフネス・失火・燃圧/トルク/EGR・Tier 2 がすべて非表示になり、安全検証対象が空であることを確認します。
    func testZeroDataAndNoCapabilitiesHideAllSections() {
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(capabilities: [])
        let presentation = EngineExtendedAnalysisPresentation.build(from: snapshot)

        XCTAssertFalse(presentation.hasAnyVisibleSection)
        XCTAssertFalse(presentation.vvtSection.isVisible)
        XCTAssertTrue(presentation.vvtSection.visibleChannels.isEmpty)
        XCTAssertFalse(presentation.knockSection.isVisible)
        XCTAssertTrue(presentation.knockSection.visibleItems.isEmpty)
        XCTAssertFalse(presentation.roughnessSection.isVisible)
        XCTAssertTrue(presentation.roughnessSection.visibleCylinders.isEmpty)
        XCTAssertFalse(presentation.misfireSection.isVisible)
        XCTAssertTrue(presentation.misfireSection.visibleCylinders.isEmpty)
        XCTAssertFalse(presentation.fuelTorqueSection.isVisible)
        XCTAssertTrue(presentation.fuelTorqueSection.visibleMetrics.isEmpty)
        XCTAssertFalse(presentation.dynamicMetricsSection.isVisible)
        XCTAssertTrue(presentation.dynamicMetricsSection.items.isEmpty)
        XCTAssertTrue(presentation.collectValidationTexts().isEmpty)
    }

    /// Capability あり・実測データ 0 件時は `isVisible == true` かつ `hasData == false` で `"--"` 表示になることを検証します。
    ///
    /// 責務: 対応 PID あり・未観測時の未観測バッジおよびプレースホルダー文字列を確認します。
    func testCapabilityOnlyShowsUnobservedPlaceholderState() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle()
        let base = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle, capabilities: [(0x01, 0x22)])
        let snapshot = AnalysisWorkspaceSnapshot(
            vehicleID: vehicle.id,
            totalVehicleSessionCount: base.totalVehicleSessionCount,
            filteredSessionCount: base.filteredSessionCount,
            analyzedSessionCount: base.analyzedSessionCount,
            pendingDownloadEstimate: base.pendingDownloadEstimate,
            appliedFilter: base.appliedFilter,
            oilThermalResolution: base.oilThermalResolution,
            hubSummary: base.hubSummary,
            engineCombustion: base.engineCombustion,
            thermalManagement: base.thermalManagement,
            drivetrain: base.drivetrain,
            drivingBehavior: base.drivingBehavior,
            electricalHealth: base.electricalHealth,
            environmentAggregate: base.environmentAggregate,
            roadRegulationSummary: base.roadRegulationSummary,
            maintenanceSummary: base.maintenanceSummary,
            vehicleCapabilities: base.vehicleCapabilities,
            supportedCanonicalMetricKeys: [
                CanonicalMetricKey.vvtIntakeAngleBank1.rawValue,
                CanonicalMetricKey.knockCorrection.rawValue,
                CanonicalMetricKey.cylinderRoughnessCyl1.rawValue,
                CanonicalMetricKey.misfireCountCyl1.rawValue
            ],
            computedAt: AnalysisPresentationTestFixtures.baseDate
        )

        let pres = EngineExtendedAnalysisPresentation.build(from: snapshot)
        XCTAssertTrue(pres.hasAnyVisibleSection)
        XCTAssertTrue(pres.vvtSection.isVisible)
        XCTAssertFalse(pres.vvtSection.hasData)
        XCTAssertEqual(pres.vvtSection.visibleChannels.first?.statusKey, "analysis.phase4.badge.unobserved")
        XCTAssertEqual(pres.vvtSection.visibleChannels.first?.sampleCountText, "--")
        XCTAssertEqual(pres.vvtSection.visibleChannels.first?.deviationMeanAbsText, "--")

        XCTAssertTrue(pres.knockSection.isVisible)
        XCTAssertEqual(pres.knockSection.correction.nonZeroSampleCountText, "--")
        XCTAssertTrue(pres.roughnessSection.isVisible)
        XCTAssertEqual(pres.roughnessSection.visibleCylinders.first?.stats.medianText, "--")
        XCTAssertTrue(pres.misfireSection.isVisible)
        XCTAssertEqual(pres.misfireSection.visibleCylinders.first?.sessionIncrementText, "--")
        XCTAssertTrue(pres.fuelTorqueSection.isVisible)
        XCTAssertEqual(pres.fuelTorqueSection.visibleMetrics.first?.kind, .fuelRailPressureRelative)
    }

    /// VVT（実角/目標角/偏差）・ノック・ラフネス・失火（`median`/`p95` が `"--"`）・燃圧/トルク/EGR・Tier 2 を網羅検証します。
    ///
    /// 責務: 正常統計・失火 `median`/`p95` `"--"` 維持・Tier 1/2 重複除外・`rev.X`・安全表現を検証します。
    func testBuildsAllEngineExtendedSectionsAndExcludesConsumedAndLocalFromTier2() throws {
        let reqVVT = OBDPIDRequest(service: 0x22, pid: 0x1010, header: 0x7E0)
        let reqKnock = OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0)
        let reqRough = OBDPIDRequest(service: 0x22, pid: 0x1012, header: 0x7E0)
        let reqMisfire = OBDPIDRequest(service: 0x22, pid: 0x1013, header: 0x7E0)
        let reqFuel = OBDPIDRequest(service: 0x01, pid: 0x22)
        let reqTier2Valid = OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7E0)
        let reqTier2Exp = OBDPIDRequest(service: 0x22, pid: 0x109A, header: 0x7E0)

        let ext = AnalysisWorkspaceExtendedSnapshot(
            engineVVTAndKnock: makeVVTAndKnockResult(reqVVT: reqVVT, reqKnock: reqKnock),
            engineCylinderRoughness: makeRoughnessAndMisfireResult(reqRough: reqRough, reqMisfire: reqMisfire),
            engineFuelTorque: makeFuelTorqueResult(reqFuel: reqFuel),
            dynamicMetricsByCategory: [
                .engine: CategoryDynamicMetricSummary(
                    category: .engine,
                    items: [
                        makeDynamicItem(req: reqVVT, key: .vvtIntakeAngleBank1, origin: .officialAdmin),
                        makeDynamicItem(req: reqFuel, key: nil, origin: .officialAdmin),
                        makeDynamicItem(req: reqTier2Exp, key: nil, origin: .officialAdmin),
                        makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x109B, header: 0x7E0), key: nil, origin: .localCustom),
                        makeDynamicItem(req: reqTier2Valid, key: nil, origin: .communityApproved, rev: 4)
                    ],
                    excludedExperimentalOrLocalCount: 2,
                    excludedUnclassifiedCount: 1
                )
            ]
        )
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            reqVVT: makeDef(reqVVT, key: .vvtIntakeAngleBank1, status: .verified, origin: .officialAdmin, rev: 2),
            reqTier2Exp: makeDef(reqTier2Exp, key: nil, status: .experimental, origin: .officialAdmin, rev: 1),
            reqTier2Valid: makeDef(reqTier2Valid, key: nil, status: .verified, origin: .communityApproved, rev: 4)
        ]

        let base = AnalysisPresentationTestFixtures.makeSnapshot(capabilities: [])
        let snapshot = AnalysisWorkspaceSnapshot(
            vehicleID: base.vehicleID, totalVehicleSessionCount: 2, filteredSessionCount: 2, analyzedSessionCount: 2,
            pendingDownloadEstimate: base.pendingDownloadEstimate, appliedFilter: base.appliedFilter,
            oilThermalResolution: base.oilThermalResolution, hubSummary: base.hubSummary,
            engineCombustion: base.engineCombustion, thermalManagement: base.thermalManagement,
            drivetrain: base.drivetrain, drivingBehavior: base.drivingBehavior,
            electricalHealth: base.electricalHealth, environmentAggregate: base.environmentAggregate,
            roadRegulationSummary: base.roadRegulationSummary, maintenanceSummary: base.maintenanceSummary,
            vehicleCapabilities: [], resolvedDefinitions: definitions,
            extendedDiagnostics: ext, computedAt: AnalysisPresentationTestFixtures.baseDate
        )

        let pres = EngineExtendedAnalysisPresentation.build(from: snapshot)
        XCTAssertTrue(pres.hasAnyVisibleSection)
        XCTAssertEqual(pres.excludedUnverifiedOrLocalCount, 3)

        let vvtRow = try XCTUnwrap(pres.vvtSection.visibleChannels.first)
        XCTAssertTrue(vvtRow.hasDeviation)
        XCTAssertEqual(vvtRow.deviationMeanAbsText, "1.8 °")
        XCTAssertEqual(vvtRow.deviationSignedMeanText, "+1.2 °")
        XCTAssertEqual(vvtRow.joinToleranceText, "±0.50 s")
        XCTAssertEqual(vvtRow.definitionRevisionText, "rev.2")
        XCTAssertEqual(vvtRow.deviationSamplingNote, "サンプリング間隔 0.5 s に基づく参考値です。")

        XCTAssertTrue(pres.knockSection.hasAnyKnockEvent)
        XCTAssertEqual(pres.knockSection.correction.nonZeroSampleCountText, "3")
        XCTAssertFalse(pres.knockSection.retard.hasObservedEvent)

        XCTAssertEqual(pres.roughnessSection.peakCylinderNumber, 2)
        XCTAssertEqual(pres.roughnessSection.interCylinderMedianRangeText, "1.50 count")

        let misfireCyl1 = try XCTUnwrap(pres.misfireSection.visibleCylinders.first)
        XCTAssertEqual(misfireCyl1.stats.minText, "0 count")
        XCTAssertEqual(misfireCyl1.stats.medianText, "--")
        XCTAssertEqual(misfireCyl1.stats.p95Text, "--")
        XCTAssertEqual(misfireCyl1.stats.maxText, "3 count")
        XCTAssertEqual(misfireCyl1.sessionIncrementText, "3 count")
        XCTAssertEqual(pres.misfireSection.occurredCylinderNumbers, [1])

        XCTAssertEqual(pres.fuelTorqueSection.visibleMetrics.count, 3)
        XCTAssertEqual(pres.dynamicMetricsSection.items.map(\.formattedCode), ["7E0 / 22 1099"])
        XCTAssertEqual(pres.dynamicMetricsSection.items.first?.stats.originKindKey, "analysis.inspector.origin.community_approved")

        AnalysisPresentationTestFixtures.assertAllSafe(pres.collectValidationTexts())
    }

    private func makeVVTAndKnockResult(
        reqVVT: OBDPIDRequest,
        reqKnock: OBDPIDRequest
    ) -> EngineVVTAndKnockDiagnosticsPolicy.Result {
        let vvtEvidence = CalculationEvidenceDescriptor(
            title: "analysis.engine.vvt.intake_bank1.title",
            usedPIDs: [.init(request: reqVVT, label: "obd.pid.vvt", definitionRevision: 2, masterSource: .bundled)],
            formulaExpression: "dev = target - actual",
            sampleCount: 20,
            limitations: ["サンプリング間隔 0.5 s に基づく参考値です。"]
        )
        let summary = EngineVVTAndKnockDiagnosticsPolicy.MetricSummary(
            sampleCount: 20, minimum: 0.0, median: 12.5, p95: 25.0, maximum: 28.0,
            latestValue: 14.0, unit: "°", medianGapSeconds: 0.5,
            definitionRevision: 2, originKind: .officialAdmin, evidence: vvtEvidence
        )
        let dev = EngineVVTAndKnockDiagnosticsPolicy.VVTDeviationSummary(
            pairedSampleCount: 18, meanSignedDeviationDegrees: 1.2, meanAbsoluteDeviationDegrees: 1.8,
            p95AbsoluteDeviationDegrees: 3.4, maximumAbsoluteDeviationDegrees: 4.1,
            joinToleranceSeconds: 0.5, evidence: vvtEvidence
        )
        let knockEvidence = CalculationEvidenceDescriptor(
            title: "analysis.engine.knock.correction.title",
            usedPIDs: [.init(request: reqKnock, label: "obd.pid.knock")],
            formulaExpression: "count(|val| > 1e-6)", sampleCount: 20
        )
        let knockSummary = EngineVVTAndKnockDiagnosticsPolicy.MetricSummary(
            sampleCount: 20, minimum: -2.0, median: 0.0, p95: 0.0, maximum: 0.0,
            latestValue: 0.0, unit: "°", medianGapSeconds: 0.5,
            definitionRevision: 1, originKind: .officialAdmin, evidence: knockEvidence
        )
        return EngineVVTAndKnockDiagnosticsPolicy.Result(
            intakeBank1: .init(channel: .intakeBank1, actual: summary, target: summary, deviation: dev),
            exhaustBank1: .init(channel: .exhaustBank1, actual: nil, target: nil, deviation: nil),
            intakeBank2: .init(channel: .intakeBank2, actual: nil, target: nil, deviation: nil),
            exhaustBank2: .init(channel: .exhaustBank2, actual: nil, target: nil, deviation: nil),
            knock: .init(
                correction: .init(canonicalMetricKey: .knockCorrection, summary: knockSummary, nonZeroSampleCount: 3),
                retard: .init(canonicalMetricKey: .knockRetard, summary: knockSummary, nonZeroSampleCount: 0)
            ),
            excludedUnverifiedOrLocalCount: 1
        )
    }

    private func makeRoughnessAndMisfireResult(
        reqRough: OBDPIDRequest,
        reqMisfire: OBDPIDRequest
    ) -> EngineCylinderRoughnessDiagnosticsPolicy.Result {
        let roughEv = CalculationEvidenceDescriptor(
            title: "analysis.engine.roughness.summary.title",
            usedPIDs: [.init(request: reqRough, label: "obd.pid.rough")],
            formulaExpression: "range = max - min", sampleCount: 30
        )
        let cyl1 = EngineCylinderRoughnessDiagnosticsPolicy.CylinderRoughnessObservation(
            cylinder: .cylinder1, sampleCount: 30, minimum: 0.0, median: 0.5, p95: 1.5, maximum: 2.0,
            latestValue: 0.4, unit: "count", medianGapSeconds: 0.5, definitionRevision: 1,
            originKind: .officialAdmin, evidence: roughEv
        )
        let cyl2 = EngineCylinderRoughnessDiagnosticsPolicy.CylinderRoughnessObservation(
            cylinder: .cylinder2, sampleCount: 30, minimum: 0.0, median: 2.0, p95: 3.0, maximum: 4.0,
            latestValue: 1.8, unit: "count", medianGapSeconds: 0.5, definitionRevision: 1,
            originKind: .officialAdmin, evidence: roughEv
        )
        let misfireEv = CalculationEvidenceDescriptor(
            title: "analysis.engine.misfire.summary.title",
            usedPIDs: [.init(request: reqMisfire, label: "obd.pid.misfire")],
            formulaExpression: "inc = sum(max(0, v[i]-v[i-1]))", sampleCount: 30
        )
        let mis1 = EngineCylinderRoughnessDiagnosticsPolicy.CylinderMisfireObservation(
            cylinder: .cylinder1, sampleCount: 30, initialValue: 0, latestValue: 3,
            minimumValue: 0, maximumValue: 3, sessionIncrement: 3, unit: "count",
            medianGapSeconds: 1.0, definitionRevision: 1, originKind: .officialAdmin, evidence: misfireEv
        )
        return EngineCylinderRoughnessDiagnosticsPolicy.Result(
            roughness: .init(
                cylinders: [cyl1, cyl2], peakCylinder: .cylinder2, peakValue: 4.0,
                interCylinderMedianRange: 1.5, interCylinderMaximumRange: 2.0, interCylinderLatestRange: 1.4,
                evidence: roughEv
            ),
            misfire: .init(
                cylinders: [mis1], totalSessionIncrement: 3,
                incrementedCylinders: [.cylinder1], occurredCylinders: [.cylinder1], evidence: misfireEv
            ),
            excludedUnverifiedOrLocalCount: 1
        )
    }

    private func makeFuelTorqueResult(reqFuel: OBDPIDRequest) -> EngineFuelTorqueDiagnosticsPolicy.Result {
        let ev = CalculationEvidenceDescriptor(
            title: "analysis.engine.fuel_rail_pressure_relative.title",
            usedPIDs: [.init(request: reqFuel, label: "obd.pid.01.22")],
            formulaExpression: "p = raw", sampleCount: 15
        )
        let fuelObs = EngineFuelTorqueDiagnosticsPolicy.MetricObservation(
            kind: .fuelRailPressureRelative, canonicalMetricKey: .fuelRailPressureRelative, sampleCount: 15,
            minValue: 300.0, medianValue: 350.0, p95Value: 400.0, maxValue: 420.0, latestValue: 360.0,
            unit: "kPa", medianGapSeconds: 0.5, definitionRevision: 1, originKind: .officialAdmin, evidence: ev
        )
        let refTorqueObs = EngineFuelTorqueDiagnosticsPolicy.MetricObservation(
            kind: .engineReferenceTorque, canonicalMetricKey: .engineReferenceTorque, sampleCount: 15,
            minValue: 250.0, medianValue: 250.0, p95Value: 250.0, maxValue: 250.0, latestValue: 250.0,
            unit: "Nm", medianGapSeconds: 1.0, definitionRevision: 1, originKind: .officialAdmin, evidence: ev
        )
        let egrObs = EngineFuelTorqueDiagnosticsPolicy.MetricObservation(
            kind: .commandedEGR, canonicalMetricKey: .commandedEGR, sampleCount: 15,
            minValue: 0.0, medianValue: 12.5, p95Value: 24.0, maxValue: 30.0, latestValue: 10.0,
            unit: "%", medianGapSeconds: 0.5, definitionRevision: 1, originKind: .officialAdmin, evidence: ev
        )
        return EngineFuelTorqueDiagnosticsPolicy.Result(
            fuelRailPressureRelative: fuelObs, fuelRailGaugePressure: nil, fuelRailAbsolutePressure: nil,
            actualEngineTorque: nil, engineReferenceTorque: refTorqueObs, engineFuelRate: nil,
            commandedEGR: egrObs, excludedUnverifiedOrLocalCount: 1
        )
    }

    private func makeDynamicItem(
        req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        origin: OBDPIDOriginKind,
        rev: Int? = nil
    ) -> CategoryDynamicMetricItem {
        let ev = CalculationEvidenceDescriptor(
            title: "analysis.dynamic.engine", usedPIDs: [.init(request: req, label: "obd.pid.dyn")],
            formulaExpression: "x = raw", sampleCount: 10
        )
        return CategoryDynamicMetricItem(
            id: req.formattedCode, request: req, canonicalMetricKey: key, category: .engine,
            displayName: "analysis.dynamic.engine", unit: "kPa", sampleCount: 10,
            minValue: 10, medianValue: 20, p95Value: 30, maxValue: 40, latestValue: 25,
            medianGapSeconds: 0.5, definitionRevision: rev, originKind: origin, evidence: ev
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
            canonicalMetricKey: key?.rawValue, nameKey: "obd.pid.test",
            requiredByteCount: 2, formula: "A", unit: "kPa",
            minimumValue: 0, maximumValue: 500, verificationStatus: status,
            masterSource: .cloudkitPublic, sourceURI: "t://eng", revision: rev, originKind: origin
        )
    }
}
