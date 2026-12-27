import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `DrivetrainExtendedAnalysisPresentation`（#15 トルコン・離散4指標・ライン圧・Tier 2）の整形・非表示・安全表現を検証します。
final class DrivetrainExtendedAnalysisPresentationTests: XCTestCase {
    /// データ 0 件かつ Capability 不在時は全拡張セクションが `isVisible == false` となることを検証します。
    ///
    /// 責務: トルコン・ギア/シフト/クラッチ/ロックアップ・ライン圧・Tier 2 がすべて非表示になり `"--"` が返ることを確認します。
    func testZeroDataAndNoCapabilitiesHideAllDrivetrainExtendedSections() {
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(capabilities: [])
        let pres = DrivetrainExtendedAnalysisPresentation.build(from: snapshot)

        XCTAssertFalse(pres.hasAnyVisibleSection)
        XCTAssertFalse(pres.torqueConverterSection.isVisible)
        XCTAssertFalse(pres.torqueConverterSection.hasSparseData)
        XCTAssertFalse(pres.torqueConverterSection.hasJoinedData)
        XCTAssertEqual(pres.torqueConverterSection.statusKey, "analysis.phase4.badge.unobserved")
        XCTAssertEqual(pres.torqueConverterSection.speedRatioMedianText, "--")
        XCTAssertEqual(pres.torqueConverterSection.slipMedianText, "--")
        XCTAssertEqual(pres.torqueConverterSection.toleranceText, "--")

        XCTAssertTrue(pres.visibleDiscreteMetrics.isEmpty)
        XCTAssertEqual(pres.discreteMetrics.count, 4)
        XCTAssertFalse(pres.linePressureSection.isVisible)
        XCTAssertEqual(pres.linePressureSection.minText, "--")
        XCTAssertFalse(pres.dynamicMetricsSection.isVisible)
        XCTAssertTrue(pres.collectValidationTexts().isEmpty)
    }

    /// 疎側 `turbine_speed` のみ観測され時刻結合 0 件時は `unjoined` ステータスと `"--"` 統計になることを検証します。
    ///
    /// 責務: 異密度結合不成立時に捏造値や 0.0 を出さず `analysis.drivetrain.extended.status.unjoined` になることを確認します。
    func testTorqueConverterUnjoinedStatusAndCapabilityOnlyVisibility() {
        let tcReq = OBDPIDRequest(service: 0x22, pid: 0x10B1, header: 0x7E1)
        let ev = CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.torque_converter.evidence.title",
            usedPIDs: [.init(request: tcReq, label: "obd.pid.turbine", definitionRevision: 2, masterSource: .bundled)],
            formulaExpression: "ratio = turbine_rpm / engine_rpm", sampleCount: 0
        )
        let unjoinedTC = DrivetrainExtendedDiagnosticsResult.TorqueConverterAnalysis(
            sparseSampleCount: 5, joinedPairCount: 0, toleranceSeconds: 0.25,
            joinedSamples: [], speedRatioStatistics: nil, slipRPMStatistics: nil, evidence: ev
        )
        let snapshot = makeSnapshot(
            extended: AnalysisWorkspaceExtendedSnapshot(
                drivetrainExtended: DrivetrainExtendedDiagnosticsResult(
                    torqueConverter: unjoinedTC, gearPosition: nil, shiftPosition: nil,
                    clutchSwitch: nil, lockupClutchState: nil, linePressure: nil
                )
            ),
            supportedKeys: [CanonicalMetricKey.linePressure.rawValue]
        )

        let pres = DrivetrainExtendedAnalysisPresentation.build(from: snapshot)
        XCTAssertTrue(pres.hasAnyVisibleSection)
        XCTAssertTrue(pres.torqueConverterSection.isVisible)
        XCTAssertTrue(pres.torqueConverterSection.hasSparseData)
        XCTAssertFalse(pres.torqueConverterSection.hasJoinedData)
        XCTAssertEqual(pres.torqueConverterSection.statusKey, "analysis.drivetrain.extended.status.unjoined")
        XCTAssertEqual(pres.torqueConverterSection.sampleCountText, "--")
        XCTAssertEqual(pres.torqueConverterSection.toleranceText, "±0.25 s")
        XCTAssertEqual(pres.torqueConverterSection.speedRatioMinText, "--")
        XCTAssertEqual(pres.torqueConverterSection.slipMaxText, "--")

        XCTAssertTrue(pres.linePressureSection.isVisible)
        XCTAssertFalse(pres.linePressureSection.hasData)
        XCTAssertEqual(pres.linePressureSection.statusKey, "analysis.phase4.badge.unobserved")
    }

    /// トルコン結合・ギア/シフト/クラッチ/ロックアップ・ライン圧・Tier 2 動的指標の正常整形と安全表現を検証します。
    ///
    /// 責務: 速度比 3 桁・スリップ 0 桁・0/1 ON 集計・小数離散値・ライン圧・Tier 1 重複除外を確認します。
    func testBuildsJoinedTorqueConverterDiscreteMetricsLinePressureAndTier2() throws {
        let snapshot = makeJoinedDrivetrainSnapshot()
        let pres = DrivetrainExtendedAnalysisPresentation.build(from: snapshot)

        XCTAssertTrue(pres.torqueConverterSection.hasJoinedData)
        XCTAssertNil(pres.torqueConverterSection.statusKey)
        XCTAssertEqual(pres.torqueConverterSection.sampleCountText, "n = 18")
        XCTAssertEqual(pres.torqueConverterSection.speedRatioMedianText, "0.850")
        XCTAssertEqual(pres.torqueConverterSection.slipMedianText, "180 rpm")
        XCTAssertEqual(pres.torqueConverterSection.definitionRevisionText, "rev.2")

        XCTAssertEqual(pres.visibleDiscreteMetrics.count, 4)
        XCTAssertEqual(pres.gearPositionSection.latestStateText, "4")
        XCTAssertFalse(pres.gearPositionSection.hasBinaryOnSummary)
        XCTAssertEqual(pres.shiftPositionSection.medianText, "2.50")
        XCTAssertTrue(pres.clutchSwitchSection.hasBinaryOnSummary)
        XCTAssertEqual(pres.clutchSwitchSection.onSampleCountText, "12")
        XCTAssertEqual(pres.clutchSwitchSection.onTransitionCountText, "4")
        XCTAssertEqual(pres.clutchSwitchSection.onRatioPercentText, "40.0 %")
        XCTAssertTrue(pres.lockupClutchSection.isVisible)
        XCTAssertFalse(pres.lockupClutchSection.hasData)

        XCTAssertEqual(pres.linePressureSection.medianText, "850.0 kPa")
        XCTAssertEqual(pres.linePressureSection.definitionRevisionText, "rev.4")
        XCTAssertEqual(pres.dynamicMetricsSection.items.map(\.formattedCode), ["7E1 / 22 10BF"])

        AnalysisPresentationTestFixtures.assertAllSafe(pres.collectValidationTexts())
    }

    /// `buildDynamicMetricsPresentation(from:)` が Tier 1 消費済み・未検証・独自・廃止定義を除外し正当 Tier 2 のみ返すことを検証します。
    ///
    /// 責務: `DrivetrainExtendedAnalysisPresentation+DynamicMetrics` のフィルタ境界と `AnalysisDynamicCategoryPresentation` 生成を確認します。
    func testBuildDynamicMetricsPresentationExcludesConsumedDeprecatedExperimentalAndLocal() throws {
        let reqStdTier1 = OBDPIDRequest(service: 0x01, pid: 0x0D)
        let reqExtConsumedByDef = OBDPIDRequest(service: 0x22, pid: 0x10B8, header: 0x7E1)
        let reqExperimental = OBDPIDRequest(service: 0x22, pid: 0x10C1, header: 0x7E1)
        let reqDeprecated = OBDPIDRequest(service: 0x22, pid: 0x10C2, header: 0x7E1)
        let reqLocalInDef = OBDPIDRequest(service: 0x22, pid: 0x10C3, header: 0x7E1)
        let reqLocalInItem = OBDPIDRequest(service: 0x22, pid: 0x10C4, header: 0x7E1)
        let reqValidTier2 = OBDPIDRequest(service: 0x22, pid: 0x10C9, header: 0x7E1)

        let tier2 = CategoryDynamicMetricSummary(
            category: .drivetrain,
            items: [
                makeDynamicItem(req: reqStdTier1, key: .vehicleSpeed, origin: .officialAdmin),
                makeDynamicItem(req: reqExtConsumedByDef, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqExperimental, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqDeprecated, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqLocalInDef, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqLocalInItem, key: nil, origin: .localCustom),
                makeDynamicItem(req: reqValidTier2, key: nil, origin: .communityApproved, rev: 6)
            ],
            excludedExperimentalOrLocalCount: 3,
            excludedUnclassifiedCount: 2
        )
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            reqExtConsumedByDef: makeDef(reqExtConsumedByDef, key: .linePressure, origin: .officialAdmin, rev: 1),
            reqExperimental: makeDef(reqExperimental, key: nil, origin: .officialAdmin, rev: 1, status: .experimental),
            reqDeprecated: makeDef(reqDeprecated, key: nil, origin: .officialAdmin, rev: 2, isDeprecated: true),
            reqLocalInDef: makeDef(reqLocalInDef, key: nil, origin: .localCustom, rev: 1),
            reqValidTier2: makeDef(reqValidTier2, key: nil, origin: .communityApproved, rev: 6)
        ]
        let snapshot = makeSnapshot(
            extended: AnalysisWorkspaceExtendedSnapshot(dynamicMetricsByCategory: [.drivetrain: tier2]),
            definitions: definitions
        )

        let dynamicPres = DrivetrainExtendedAnalysisPresentation.buildDynamicMetricsPresentation(from: snapshot)
        XCTAssertTrue(dynamicPres.isVisible)
        XCTAssertEqual(dynamicPres.category, .drivetrain)
        XCTAssertEqual(dynamicPres.excludedExperimentalOrLocalCount, 3)
        XCTAssertEqual(dynamicPres.excludedUnclassifiedCount, 2)
        XCTAssertEqual(dynamicPres.tiles.map(\.hexCode), ["7E1 / 22 10C9"])
        XCTAssertEqual(dynamicPres.tiles.first?.revisionLabel, "rev.6")
        XCTAssertEqual(dynamicPres.tiles.first?.originKindKey, "analysis.inspector.origin.community_approved")
        AnalysisPresentationTestFixtures.assertAllSafe(dynamicPres.tiles.flatMap { $0.inspector.collectValidationTexts() })
    }

    private func makeJoinedDrivetrainSnapshot() -> AnalysisWorkspaceSnapshot {
        let reqTC = OBDPIDRequest(service: 0x22, pid: 0x10B1, header: 0x7E1)
        let reqGear = OBDPIDRequest(service: 0x22, pid: 0x10B2, header: 0x7E1)
        let reqShift = OBDPIDRequest(service: 0x22, pid: 0x10B3, header: 0x7E1)
        let reqClutch = OBDPIDRequest(service: 0x22, pid: 0x10B4, header: 0x7E1)
        let reqLine = OBDPIDRequest(service: 0x22, pid: 0x10B6, header: 0x7E1)
        let reqTier2 = OBDPIDRequest(service: 0x22, pid: 0x10BF, header: 0x7E1)

        let tc = DrivetrainExtendedDiagnosticsResult.TorqueConverterAnalysis(
            sparseSampleCount: 20, joinedPairCount: 18, toleranceSeconds: 0.25, joinedSamples: [],
            speedRatioStatistics: makeStats(min: 0.52, med: 0.85, p95: 0.98, max: 1.01, latest: 0.91, n: 18),
            slipRPMStatistics: makeStats(min: 10, med: 180, p95: 620, max: 840, latest: 140, n: 18),
            evidence: makeEvidence("analysis.drivetrain.torque_converter.evidence.title", req: reqTC, n: 18)
        )
        let gearObs = DrivetrainExtendedDiagnosticsResult.DiscreteMetricObservation(
            canonicalMetricKey: .gearPosition, request: reqGear, displayName: "obd.pid.gear", unit: "gear",
            statistics: makeStats(min: 1, med: 3, p95: 5, max: 6, latest: 4, n: 30),
            stateCounts: [.init(stateValue: 3, stateLabel: "3rd", sampleCount: 15, ratio: 0.5)],
            onSampleCount: nil, onTransitionCount: nil, onRatio: nil,
            evidence: makeEvidence("analysis.phase4.drivetrain.gear_position.title", req: reqGear, n: 30)
        )
        let shiftObs = DrivetrainExtendedDiagnosticsResult.DiscreteMetricObservation(
            canonicalMetricKey: .shiftPosition, request: reqShift, displayName: "obd.pid.shift", unit: "state",
            statistics: makeStats(min: 0, med: 2.5, p95: 3, max: 3, latest: 2.5, n: 10),
            stateCounts: [.init(stateValue: 2.5, stateLabel: "D", sampleCount: 8, ratio: 0.8)],
            onSampleCount: nil, onTransitionCount: nil, onRatio: nil,
            evidence: makeEvidence("analysis.phase4.drivetrain.shift_position.title", req: reqShift, n: 10)
        )
        let clutchObs = DrivetrainExtendedDiagnosticsResult.DiscreteMetricObservation(
            canonicalMetricKey: .clutchSwitch, request: reqClutch, displayName: "obd.pid.clutch", unit: "state",
            statistics: makeStats(min: 0, med: 0, p95: 1, max: 1, latest: 1, n: 30),
            stateCounts: [.init(stateValue: 1, stateLabel: "ON", sampleCount: 12, ratio: 0.4)],
            onSampleCount: 12, onTransitionCount: 4, onRatio: 0.4,
            evidence: makeEvidence("analysis.phase4.drivetrain.clutch_switch.title", req: reqClutch, n: 30)
        )
        let lineObs = DrivetrainExtendedDiagnosticsResult.ContinuousMetricObservation(
            canonicalMetricKey: .linePressure, request: reqLine, displayName: "obd.pid.line", unit: "kPa",
            statistics: makeStats(min: 420, med: 850, p95: 1180, max: 1240, latest: 890, n: 40),
            evidence: makeEvidence("analysis.phase4.drivetrain.line_pressure.title", req: reqLine, n: 40)
        )
        let tier2 = CategoryDynamicMetricSummary(
            category: .drivetrain,
            items: [
                makeDynamicItem(req: reqGear, key: .gearPosition, origin: .officialAdmin),
                makeDynamicItem(req: reqLine, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x10C0, header: 0x7E1), key: nil, origin: .localCustom),
                makeDynamicItem(req: reqTier2, key: nil, origin: .communityApproved, rev: 3)
            ],
            excludedExperimentalOrLocalCount: 1, excludedUnclassifiedCount: 0
        )
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            reqTC: makeDef(reqTC, key: .turbineSpeed, origin: .officialAdmin, rev: 2),
            reqLine: makeDef(reqLine, key: .linePressure, origin: .officialAdmin, rev: 4),
            reqTier2: makeDef(reqTier2, key: nil, origin: .communityApproved, rev: 3)
        ]
        return makeSnapshot(
            extended: AnalysisWorkspaceExtendedSnapshot(
                drivetrainExtended: DrivetrainExtendedDiagnosticsResult(
                    torqueConverter: tc, gearPosition: gearObs, shiftPosition: shiftObs,
                    clutchSwitch: clutchObs, lockupClutchState: nil, linePressure: lineObs
                ),
                dynamicMetricsByCategory: [.drivetrain: tier2]
            ),
            definitions: definitions,
            supportedKeys: [CanonicalMetricKey.lockupClutchState.rawValue]
        )
    }

    private func makeSnapshot(
        extended: AnalysisWorkspaceExtendedSnapshot,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:],
        supportedKeys: Set<String> = []
    ) -> AnalysisWorkspaceSnapshot {
        let base = AnalysisPresentationTestFixtures.makeSnapshot(capabilities: [])
        return AnalysisWorkspaceSnapshot(
            vehicleID: base.vehicleID, totalVehicleSessionCount: 2, filteredSessionCount: 2, analyzedSessionCount: 2,
            pendingDownloadEstimate: base.pendingDownloadEstimate, appliedFilter: base.appliedFilter,
            oilThermalResolution: base.oilThermalResolution, hubSummary: base.hubSummary,
            engineCombustion: base.engineCombustion, thermalManagement: base.thermalManagement,
            drivetrain: base.drivetrain, drivingBehavior: base.drivingBehavior,
            electricalHealth: base.electricalHealth, environmentAggregate: base.environmentAggregate,
            roadRegulationSummary: base.roadRegulationSummary, maintenanceSummary: base.maintenanceSummary,
            vehicleCapabilities: [], resolvedDefinitions: definitions,
            supportedCanonicalMetricKeys: supportedKeys, extendedDiagnostics: extended,
            computedAt: AnalysisPresentationTestFixtures.baseDate
        )
    }

    private func makeStats(min: Double, med: Double, p95: Double, max: Double, latest: Double, n: Int) -> TelemetryMetricStatistics {
        TelemetryMetricStatistics(
            median: med, p95: p95, minimum: min, maximum: max, iqr: 1, mad: 0.5,
            sampleCount: n, excludedOutOfRangeCount: 0, latestValue: latest
        )
    }

    private func makeEvidence(_ title: String, req: OBDPIDRequest, n: Int) -> CalculationEvidenceDescriptor {
        CalculationEvidenceDescriptor(
            title: title, usedPIDs: [.init(request: req, label: title)],
            formulaExpression: "y = x", sampleCount: n,
            limitations: ["サンプリング間隔 0.25 s に基づく客観統計です。"]
        )
    }

    private func makeDynamicItem(req: OBDPIDRequest, key: CanonicalMetricKey?, origin: OBDPIDOriginKind, rev: Int? = nil) -> CategoryDynamicMetricItem {
        CategoryDynamicMetricItem(
            id: req.formattedCode, request: req, canonicalMetricKey: key, category: .drivetrain,
            displayName: "analysis.dynamic.dt", unit: "kPa", sampleCount: 10,
            minValue: 10, medianValue: 20, p95Value: 30, maxValue: 40, latestValue: 25,
            medianGapSeconds: 0.5, definitionRevision: rev, originKind: origin,
            evidence: makeEvidence("analysis.dynamic.dt", req: req, n: 10)
        )
    }

    private func makeDef(
        _ req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        origin: OBDPIDOriginKind,
        rev: Int,
        status: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: req.service, pid: req.pid, header: req.header, vehicleModelCode: "ZD8",
            canonicalMetricKey: key?.rawValue, nameKey: "obd.pid.dt",
            requiredByteCount: 2, formula: "A", unit: "kPa",
            minimumValue: 0, maximumValue: 2000, verificationStatus: status,
            isDeprecated: isDeprecated, masterSource: .cloudkitPublic,
            sourceURI: "t://dt", revision: rev, originKind: origin
        )
    }
}
