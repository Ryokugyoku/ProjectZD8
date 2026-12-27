import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `DrivingExtendedAnalysisPresentation`（#16 シャシー拡張診断）の純粋表示変換を検証します。
final class DrivingExtendedAnalysisPresentationTests: XCTestCase {
    /// 正常系：操舵角・ブレーキON回数/秒数/油圧・4輪`"km/h"`統一・左右前後差・横前後G/ヨーレートを検証します。
    ///
    /// 責務: 全7セクションの数値整形・単位統一・`ⓘ` 根拠・安全表現を確認します。
    func testBuildsFullDrivingExtendedPresentation() {
        let reqSteering = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let defSteering = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, vehicleModelCode: "ZD8",
            nameKey: "obd.pid.zd8.22.1029.name", requiredByteCount: 2, formula: "s16(A, B)",
            unit: "°", minimumValue: -720, maximumValue: 720,
            verificationStatus: .verified, masterSource: .bundled, sourceURI: "t://zd8",
            revision: 3, originKind: .officialAdmin
        )
        let result = makeFullDrivingResult(steeringRequest: reqSteering)
        let presentation = DrivingExtendedAnalysisPresentation.build(
            from: result,
            definitions: [reqSteering: defSteering]
        )

        XCTAssertTrue(presentation.isVisible)
        XCTAssertEqual(presentation.analyzedSessionCount, 3)
        assertSteeringSection(presentation.steeringSection)
        assertBrakeSections(presentation)
        assertWheelSpeedsSection(presentation.wheelSpeedsSection)
        assertMotionSections(presentation)
        verifyCatalogAndSafety(presentation)
    }

    /// 4輪一部欠測・車輪速差未結合・空単位フォールバック・`medianGap` 境界・`Snapshot` 経由構築を検証します。
    ///
    /// 責務: 単位 `"km/h"` 強制統一、欠測コーナー非表示、`medianGap` 3段階フォーマットを確認します。
    func testPartialWheelSpeedsUnitOverrideMedianGapBoundariesAndSnapshotBuild() {
        let fl = makeMetric(unit: "mph", count: 8, min: 10.0, median: 45.0, p95: 80.0, max: 85.0, latest: 50.0)
        let frZero = makeMetric(unit: "", count: 0, min: 0, median: 0, p95: 0, max: 0, latest: nil)
        let wheelSpeeds = DrivingChassisDynamicsResult.WheelSpeedsSummary(
            unifiedUnit: "mph",
            frontLeft: fl,
            frontRight: frZero,
            rearLeft: nil,
            rearRight: nil,
            leftRightDifference: nil,
            frontRearDifference: makeMetric(unit: "", count: 0, min: 0, median: 0, p95: 0, max: 0, latest: nil)
        )
        let brake12s = makeBrakeSwitch(onEvents: 1, onRatio: 0.5, onSeconds: 12.0, observedSeconds: 24.0, medianGap: 12.54)
        let chassis = DrivingChassisDynamicsResult(
            analyzedSessionCount: 1,
            steeringAngle: makeSteering(latest: nil, maxLeft: nil, maxRight: 95.2),
            brakeSwitch: brake12s,
            brakePressure: makeMetric(unit: "   ", count: 4, min: 10, median: 50, p95: 90, max: 100, latest: nil),
            wheelSpeeds: wheelSpeeds,
            lateralAcceleration: makeMetric(unit: "", count: 2, min: -0.2, median: 0.0, p95: 0.1, max: 0.2, latest: 0.1),
            longitudinalAcceleration: nil,
            yawRate: makeMetric(unit: "", count: 2, min: -5.0, median: 0.0, p95: 4.0, max: 5.0, latest: 1.5)
        )

        let snapshot = makeSnapshot(
            extendedDiagnostics: AnalysisWorkspaceExtendedSnapshot(drivingChassisDynamics: chassis)
        )
        let presentation = DrivingExtendedAnalysisPresentation.build(from: snapshot)

        XCTAssertTrue(presentation.isVisible)
        XCTAssertEqual(presentation.steeringSection.latestAngleText, "--")
        XCTAssertEqual(presentation.steeringSection.maxLeftAngleText, "--")
        XCTAssertEqual(presentation.steeringSection.maxRightAngleText, "95.2 °")
        XCTAssertEqual(presentation.brakeSwitchSection.medianGapText, "12.5 s")
        XCTAssertEqual(presentation.brakePressureSection.unit, "kPa")
        XCTAssertEqual(presentation.brakePressureSection.latestText, "--")
        XCTAssertEqual(presentation.lateralAccelerationSection.unit, "m/s²")
        XCTAssertFalse(presentation.longitudinalAccelerationSection.isVisible)
        XCTAssertEqual(presentation.yawRateSection.unit, "°/s")

        let ws = presentation.wheelSpeedsSection
        XCTAssertTrue(ws.isVisible)
        XCTAssertEqual(ws.unifiedUnit, "km/h")
        XCTAssertTrue(ws.frontLeft.hasData)
        XCTAssertEqual(ws.frontLeft.unit, "km/h")
        XCTAssertEqual(ws.frontLeft.medianText, "45.0 km/h")
        XCTAssertFalse(ws.frontRight.hasData)
        XCTAssertEqual(ws.frontRight.unit, "km/h")
        XCTAssertEqual(ws.frontRight.medianText, "--")
        XCTAssertNil(ws.frontRight.inspector)
        XCTAssertFalse(ws.rearLeft.hasData)
        XCTAssertFalse(ws.leftRightDifference.isVisible)
        XCTAssertEqual(ws.leftRightDifference.unit, "km/h")
        XCTAssertFalse(ws.frontRearDifference.isVisible)

        let brakeLongGap = DrivingChassisDynamicsResult(
            analyzedSessionCount: 1,
            steeringAngle: nil,
            brakeSwitch: makeBrakeSwitch(onEvents: 1, onRatio: 0.1, onSeconds: 5.0, observedSeconds: 65.0, medianGap: 75.0),
            brakePressure: nil,
            wheelSpeeds: nil,
            lateralAcceleration: nil,
            longitudinalAcceleration: nil,
            yawRate: nil
        )
        let longGapPresentation = DrivingExtendedAnalysisPresentation.build(from: brakeLongGap)
        XCTAssertEqual(longGapPresentation.brakeSwitchSection.medianGapText, "1 m 15 s")
    }

    /// 全指標 0 件・`nil`・負値境界時に全セクションが非表示かつ欠測表記 `"--"` となることを検証します。
    ///
    /// 責務: サンプル 0 件時の非表示ガード・`"0"` / `"--"` 保持・`inspector == nil` を確認します。
    func testHidesAllSectionsWhenEmptyOrZeroSamples() {
        let zeroSteering = DrivingChassisDynamicsResult.SteeringSummary(
            statistics: makeMetric(unit: "°", count: 0, min: 0, median: 0, p95: 0, max: 0, latest: nil),
            maxLeftAngleDegrees: nil,
            maxRightAngleDegrees: nil,
            maxAbsoluteAngleDegrees: 0
        )
        let zeroBrake = makeBrakeSwitch(onEvents: 0, onRatio: 0, onSeconds: 0, observedSeconds: 0, medianGap: nil, count: 0)
        let emptyResult = DrivingChassisDynamicsResult(
            analyzedSessionCount: -3,
            steeringAngle: zeroSteering,
            brakeSwitch: zeroBrake,
            brakePressure: nil,
            wheelSpeeds: DrivingChassisDynamicsResult.WheelSpeedsSummary(
                frontLeft: nil, frontRight: nil, rearLeft: nil, rearRight: nil,
                leftRightDifference: nil, frontRearDifference: nil
            ),
            lateralAcceleration: nil,
            longitudinalAcceleration: nil,
            yawRate: nil
        )

        let presentation = DrivingExtendedAnalysisPresentation.build(from: emptyResult)

        XCTAssertFalse(presentation.isVisible)
        XCTAssertEqual(presentation.analyzedSessionCount, 0)
        XCTAssertFalse(presentation.steeringSection.isVisible)
        XCTAssertEqual(presentation.steeringSection.minAngleText, "--")
        XCTAssertNil(presentation.steeringSection.inspector)
        XCTAssertFalse(presentation.brakeSwitchSection.isVisible)
        XCTAssertEqual(presentation.brakeSwitchSection.onEventCountText, "--")
        XCTAssertEqual(presentation.brakeSwitchSection.onTotalSecondsText, "--")
        XCTAssertEqual(presentation.brakeSwitchSection.medianGapText, "--")
        XCTAssertNil(presentation.brakeSwitchSection.inspector)
        XCTAssertFalse(presentation.brakePressureSection.isVisible)
        XCTAssertFalse(presentation.wheelSpeedsSection.isVisible)
        XCTAssertTrue(presentation.wheelSpeedsSection.corners.allSatisfy {
            !$0.hasData && $0.unit == "km/h" && $0.minText == "--" && $0.inspector == nil
        })
        XCTAssertFalse(presentation.lateralAccelerationSection.isVisible)
        XCTAssertFalse(presentation.longitudinalAccelerationSection.isVisible)
        XCTAssertFalse(presentation.yawRateSection.isVisible)
        XCTAssertTrue(presentation.collectValidationTexts().isEmpty)
    }

    /// `buildDynamicMetricsPresentation(from:)` が Tier 1 消費済み・`.experimental`・`.localCustom`・`isDeprecated` を除外することを検証します。
    ///
    /// 責務: シャシー拡張消費済み PID と無効定義を除外し、正当な走行系 Tier 2 指標のみが残存することを確認します。
    func testBuildDynamicMetricsPresentationExcludesTier1AndIneligibleItems() {
        let reqWheelFL = OBDPIDRequest(service: 0x22, pid: 0x1024, header: 0x7B0)
        let reqBrakeDef = OBDPIDRequest(service: 0x22, pid: 0x1233, header: 0x7A2)
        let reqExp = OBDPIDRequest(service: 0x22, pid: 0x1231, header: 0x7A2)
        let reqLocalDef = OBDPIDRequest(service: 0x22, pid: 0x1234, header: 0x7A2)
        let reqDeprecated = OBDPIDRequest(service: 0x22, pid: 0x124A, header: 0x7A2)
        let reqValidTier2 = OBDPIDRequest(service: 0x22, pid: 0x10E3, header: 0x7A2)

        let chassis = DrivingChassisDynamicsResult(
            analyzedSessionCount: 1, steeringAngle: nil, brakeSwitch: nil, brakePressure: nil,
            wheelSpeeds: DrivingChassisDynamicsResult.WheelSpeedsSummary(
                frontLeft: makeMetric(request: reqWheelFL, unit: "km/h", count: 10, min: 10, median: 40, p95: 70, max: 80, latest: 50),
                frontRight: nil, rearLeft: nil, rearRight: nil, leftRightDifference: nil, frontRearDifference: nil
            ),
            lateralAcceleration: nil, longitudinalAcceleration: nil, yawRate: nil
        )
        let tier2Summary = CategoryDynamicMetricSummary(
            category: .drivingBehavior,
            items: [
                makeDynamicItem(req: OBDPIDRequest(service: 0x01, pid: 0x0D), key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0), key: .steeringAngle, origin: .officialAdmin),
                makeDynamicItem(req: reqWheelFL, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqBrakeDef, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqExp, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x1232, header: 0x7A2), key: nil, origin: .localCustom),
                makeDynamicItem(req: reqLocalDef, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqDeprecated, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqValidTier2, key: nil, origin: .communityApproved, rev: 4)
            ],
            excludedExperimentalOrLocalCount: 2,
            excludedUnclassifiedCount: 1
        )
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            reqBrakeDef: makeDef(reqBrakeDef, key: .brakeSwitch, status: .verified, origin: .officialAdmin, rev: 3),
            reqExp: makeDef(reqExp, key: nil, status: .experimental, origin: .officialAdmin, rev: 1),
            reqLocalDef: makeDef(reqLocalDef, key: nil, status: .verified, origin: .localCustom, rev: 1),
            reqDeprecated: makeDef(reqDeprecated, key: nil, status: .verified, origin: .officialAdmin, rev: 2, isDeprecated: true),
            reqValidTier2: makeDef(reqValidTier2, key: nil, status: .verified, origin: .communityApproved, rev: 4)
        ]

        let snapshot = makeSnapshot(
            extendedDiagnostics: AnalysisWorkspaceExtendedSnapshot(
                drivingChassisDynamics: chassis,
                dynamicMetricsByCategory: [.drivingBehavior: tier2Summary]
            ),
            resolvedDefinitions: definitions
        )

        let dynamic = DrivingExtendedAnalysisPresentation.buildDynamicMetricsPresentation(from: snapshot)
        XCTAssertTrue(dynamic.isVisible)
        XCTAssertEqual(dynamic.tiles.map(\.hexCode), ["7A2 / 22 10E3"])
        XCTAssertEqual(dynamic.tiles.first?.revisionLabel, "rev.4")
        XCTAssertEqual(dynamic.tiles.first?.originKindKey, "analysis.inspector.origin.community_approved")
        XCTAssertEqual(dynamic.tiles.first?.inspector.pidItems.first?.revisionText, "rev.4")
        XCTAssertEqual(dynamic.excludedExperimentalOrLocalCount, 2)
        XCTAssertEqual(dynamic.excludedUnclassifiedCount, 1)
        AnalysisPresentationTestFixtures.assertAllSafe(dynamic.tiles.flatMap { $0.inspector.collectValidationTexts() })
    }

    private func assertSteeringSection(_ section: DrivingExtendedAnalysisPresentation.SteeringSection) {
        XCTAssertTrue(section.isVisible)
        XCTAssertEqual(section.unit, "°")
        XCTAssertEqual(section.sampleCount, 40)
        XCTAssertEqual(section.sampleCountText, "40")
        XCTAssertEqual(section.minAngleText, "-120.5 °")
        XCTAssertEqual(section.medianAngleText, "2.0 °")
        XCTAssertEqual(section.p95AngleText, "95.0 °")
        XCTAssertEqual(section.maxAngleText, "110.2 °")
        XCTAssertEqual(section.latestAngleText, "12.3 °")
        XCTAssertEqual(section.maxLeftAngleText, "110.2 °")
        XCTAssertEqual(section.maxRightAngleText, "120.5 °")
        XCTAssertEqual(section.maxAbsoluteAngleText, "120.5 °")
        XCTAssertEqual(section.inspector?.pidItems.first?.revisionText, "rev.3")
        XCTAssertEqual(section.inspector?.pidItems.first?.originKindKey, "analysis.inspector.origin.official_admin")
    }

    private func assertBrakeSections(_ presentation: DrivingExtendedAnalysisPresentation) {
        let bs = presentation.brakeSwitchSection
        XCTAssertTrue(bs.isVisible)
        XCTAssertEqual(bs.sampleCount, 50)
        XCTAssertEqual(bs.onSampleCount, 10)
        XCTAssertEqual(bs.onEventCount, 3)
        XCTAssertEqual(bs.onEventCountText, "3")
        XCTAssertEqual(bs.onRatioPercentText, "20.0 %")
        XCTAssertEqual(bs.onTotalSecondsText, "14.2 s")
        XCTAssertEqual(bs.onTotalDurationText, "14 s")
        XCTAssertEqual(bs.totalObservedSecondsText, "75.0 s")
        XCTAssertEqual(bs.totalObservedDurationText, "1 m 15 s")
        XCTAssertEqual(bs.medianGapText, "0.25 s")
        XCTAssertNotNil(bs.inspector)

        let bp = presentation.brakePressureSection
        XCTAssertTrue(bp.isVisible)
        XCTAssertEqual(bp.unit, "kPa")
        XCTAssertEqual(bp.minText, "0.0 kPa")
        XCTAssertEqual(bp.maxText, "4250.5 kPa")
        XCTAssertNotNil(bp.inspector)
    }

    private func assertWheelSpeedsSection(_ ws: DrivingExtendedAnalysisPresentation.WheelSpeedsSection) {
        XCTAssertTrue(ws.isVisible)
        XCTAssertEqual(ws.unifiedUnit, "km/h")
        XCTAssertEqual(ws.corners.map(\.id), [.frontLeft, .frontRight, .rearLeft, .rearRight])
        XCTAssertTrue(ws.corners.allSatisfy { $0.hasData && $0.unit == "km/h" })
        XCTAssertEqual(ws.frontLeft.medianText, "60.0 km/h")
        XCTAssertEqual(ws.rearRight.maxText, "92.3 km/h")
        XCTAssertTrue(ws.leftRightDifference.isVisible)
        XCTAssertEqual(ws.leftRightDifference.unit, "km/h")
        XCTAssertEqual(ws.leftRightDifference.p95Text, "1.8 km/h")
        XCTAssertTrue(ws.frontRearDifference.isVisible)
        XCTAssertEqual(ws.frontRearDifference.unit, "km/h")
        XCTAssertEqual(ws.frontRearDifference.maxText, "3.1 km/h")
    }

    private func assertMotionSections(_ presentation: DrivingExtendedAnalysisPresentation) {
        XCTAssertTrue(presentation.lateralAccelerationSection.isVisible)
        XCTAssertEqual(presentation.lateralAccelerationSection.unit, "m/s²")
        XCTAssertEqual(presentation.lateralAccelerationSection.minText, "-6.42 m/s²")
        XCTAssertEqual(presentation.lateralAccelerationSection.maxText, "6.85 m/s²")
        XCTAssertTrue(presentation.longitudinalAccelerationSection.isVisible)
        XCTAssertEqual(presentation.longitudinalAccelerationSection.unit, "m/s²")
        XCTAssertEqual(presentation.longitudinalAccelerationSection.minText, "-7.10 m/s²")
        XCTAssertTrue(presentation.yawRateSection.isVisible)
        XCTAssertEqual(presentation.yawRateSection.unit, "°/s")
        XCTAssertEqual(presentation.yawRateSection.p95Text, "24.6 °/s")
    }

    private func makeFullDrivingResult(steeringRequest: OBDPIDRequest) -> DrivingChassisDynamicsResult {
        let ws = DrivingChassisDynamicsResult.WheelSpeedsSummary(
            frontLeft: makeMetric(unit: "km/h", count: 30, min: 0.0, median: 60.0, p95: 88.0, max: 92.0, latest: 55.0),
            frontRight: makeMetric(unit: "km/h", count: 30, min: 0.0, median: 60.2, p95: 88.1, max: 92.1, latest: 55.2),
            rearLeft: makeMetric(unit: "km/h", count: 30, min: 0.0, median: 59.9, p95: 87.8, max: 92.0, latest: 54.9),
            rearRight: makeMetric(unit: "km/h", count: 30, min: 0.0, median: 60.1, p95: 88.0, max: 92.3, latest: 55.1),
            leftRightDifference: makeMetric(unit: "km/h", count: 28, min: 0.0, median: 0.3, p95: 1.8, max: 2.4, latest: 0.2),
            frontRearDifference: makeMetric(unit: "km/h", count: 28, min: 0.0, median: 0.4, p95: 2.1, max: 3.1, latest: 0.3)
        )
        return DrivingChassisDynamicsResult(
            analyzedSessionCount: 3,
            steeringAngle: makeSteering(request: steeringRequest, latest: 12.3, maxLeft: 110.2, maxRight: 120.5),
            brakeSwitch: makeBrakeSwitch(onEvents: 3, onRatio: 0.2, onSeconds: 14.2, observedSeconds: 75.0, medianGap: 0.25),
            brakePressure: makeMetric(unit: "kPa", count: 25, min: 0.0, median: 320.0, p95: 3800.0, max: 4250.5, latest: 120.0),
            wheelSpeeds: ws,
            lateralAcceleration: makeMetric(unit: "m/s²", count: 35, min: -6.42, median: 0.05, p95: 4.12, max: 6.85, latest: 0.12),
            longitudinalAcceleration: makeMetric(unit: "m/s²", count: 35, min: -7.10, median: 0.02, p95: 3.45, max: 4.20, latest: -0.25),
            yawRate: makeMetric(unit: "°/s", count: 35, min: -28.0, median: 0.1, p95: 24.6, max: 31.2, latest: 1.4)
        )
    }

    private func makeSteering(
        request: OBDPIDRequest = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0),
        latest: Double?,
        maxLeft: Double?,
        maxRight: Double?
    ) -> DrivingChassisDynamicsResult.SteeringSummary {
        let stats = makeMetric(
            request: request, unit: "°", count: 40,
            min: -120.5, median: 2.0, p95: 95.0, max: 110.2, latest: latest
        )
        return DrivingChassisDynamicsResult.SteeringSummary(
            statistics: stats,
            maxLeftAngleDegrees: maxLeft,
            maxRightAngleDegrees: maxRight,
            maxAbsoluteAngleDegrees: max(maxLeft ?? 0, maxRight ?? 0)
        )
    }

    private func makeBrakeSwitch(
        onEvents: Int,
        onRatio: Double,
        onSeconds: TimeInterval,
        observedSeconds: TimeInterval,
        medianGap: TimeInterval?,
        count: Int = 50
    ) -> DrivingChassisDynamicsResult.BrakeSwitchSummary {
        DrivingChassisDynamicsResult.BrakeSwitchSummary(
            sampleCount: count,
            onSampleCount: count > 0 ? 10 : 0,
            onEventCount: onEvents,
            onSampleRatio: onRatio,
            onTotalSeconds: onSeconds,
            totalObservedSeconds: observedSeconds,
            medianGapSeconds: medianGap,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.driving.chassis.brake_switch.evidence.title",
                formulaExpression: "on_seconds = sum(dt | value >= 0.5)",
                sampleCount: count
            )
        )
    }

    private func makeMetric(
        request: OBDPIDRequest = OBDPIDRequest(service: 0x22, pid: 0x1024, header: 0x7B0),
        unit: String,
        count: Int,
        min: Double,
        median: Double,
        p95: Double,
        max: Double,
        latest: Double?
    ) -> DrivingChassisDynamicsResult.MetricSummary {
        DrivingChassisDynamicsResult.MetricSummary(
            unit: unit,
            sampleCount: count,
            minValue: min,
            medianValue: median,
            p95Value: p95,
            maxValue: max,
            latestValue: latest,
            evidence: CalculationEvidenceDescriptor(
                title: "analysis.driving.chassis.metric.evidence.title",
                usedPIDs: [.init(request: request, label: "obd.pid.test")],
                formulaExpression: "median / p95",
                sampleCount: count
            )
        )
    }

    private func makeSnapshot(
        extendedDiagnostics: AnalysisWorkspaceExtendedSnapshot,
        resolvedDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> AnalysisWorkspaceSnapshot {
        let base = AnalysisPresentationTestFixtures.makeSnapshot(capabilities: [])
        return AnalysisWorkspaceSnapshot(
            vehicleID: base.vehicleID,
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
            vehicleCapabilities: [],
            resolvedDefinitions: resolvedDefinitions,
            extendedDiagnostics: extendedDiagnostics,
            computedAt: base.computedAt
        )
    }

    private func makeDynamicItem(
        req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        origin: OBDPIDOriginKind,
        rev: Int? = 1
    ) -> CategoryDynamicMetricItem {
        let ev = CalculationEvidenceDescriptor(
            title: "analysis.dynamic.driving", usedPIDs: [.init(request: req, label: "obd.pid.driving")],
            formulaExpression: "x = raw", sampleCount: 10,
            limitations: ["サンプリング間隔 1.0 s を確認済みです。"]
        )
        return CategoryDynamicMetricItem(
            id: req.formattedCode, request: req, canonicalMetricKey: key, category: .drivingBehavior,
            displayName: "analysis.dynamic.driving", unit: "u", sampleCount: 10,
            minValue: 1, medianValue: 5, p95Value: 9, maxValue: 10, latestValue: 6,
            medianGapSeconds: 1.0, definitionRevision: rev, originKind: origin, evidence: ev
        )
    }

    private func makeDef(
        _ req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        status: OBDPIDVerificationStatus,
        origin: OBDPIDOriginKind,
        rev: Int,
        isDeprecated: Bool = false
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: req.service, pid: req.pid, header: req.header,
            vehicleModelCode: req.header == nil ? nil : "ZD8",
            canonicalMetricKey: key?.rawValue, nameKey: "obd.pid.driving",
            requiredByteCount: 1, formula: "A", unit: "u",
            minimumValue: 0, maximumValue: 255, verificationStatus: status,
            isDeprecated: isDeprecated, masterSource: .bundled, sourceURI: "t://drv",
            revision: rev, originKind: origin
        )
    }

    private func verifyCatalogAndSafety(_ presentation: DrivingExtendedAnalysisPresentation) {
        let keys = [
            presentation.sectionTitleKey,
            presentation.steeringSection.titleKey,
            presentation.brakeSwitchSection.titleKey,
            presentation.brakePressureSection.titleKey,
            presentation.wheelSpeedsSection.titleKey,
            presentation.wheelSpeedsSection.frontLeft.titleKey,
            presentation.wheelSpeedsSection.frontRight.titleKey,
            presentation.wheelSpeedsSection.rearLeft.titleKey,
            presentation.wheelSpeedsSection.rearRight.titleKey,
            presentation.wheelSpeedsSection.leftRightDifference.titleKey,
            presentation.wheelSpeedsSection.frontRearDifference.titleKey,
            presentation.lateralAccelerationSection.titleKey,
            presentation.longitudinalAccelerationSection.titleKey,
            presentation.yawRateSection.titleKey
        ]
        var texts = presentation.collectValidationTexts()
        for key in keys {
            let ja = AnalysisPresentationTextCatalog.text(for: key, language: .ja)
            let en = AnalysisPresentationTextCatalog.text(for: key, language: .en)
            XCTAssertNotNil(ja, "未登録キー(ja): \(key)")
            XCTAssertNotNil(en, "未登録キー(en): \(key)")
            texts.append(contentsOf: [ja ?? "", en ?? ""])
        }
        AnalysisPresentationTestFixtures.assertAllSafe(texts)
    }
}
