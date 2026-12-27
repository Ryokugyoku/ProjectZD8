import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `ElectricalExtendedAnalysisPresentation`（#17 電装拡張診断）の純粋表示変換を検証します。
final class ElectricalExtendedAnalysisPresentationTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_750_000_000)

    /// 正常系：バッテリー電流/温度/SOC・オルタネーター・オドメータ増分（単調非減少・2点以上）を検証します。
    ///
    /// 責務: 符号付き電流表記、5指標表示、オドメータ増分算出、カタログ文言および安全表現を確認します。
    func testBuildsFullElectricalExtendedPresentation() {
        let odoReq = OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2)
        let odoDef = OBDPIDDefinition(
            service: 0x22, pid: 0x10E5, header: 0x7A2, vehicleModelCode: "ZD8",
            nameKey: "obd.pid.zd8.22.10E5.name", requiredByteCount: 2, formula: "(A * 256 + B) * 2",
            unit: "km", minimumValue: 0, maximumValue: 131_070,
            verificationStatus: .verified, masterSource: .bundled, sourceURI: "t://zd8",
            revision: 3, originKind: .officialAdmin
        )
        let result = makeFullElectricalExtendedResult(odoRequest: odoReq)
        let presentation = ElectricalExtendedAnalysisPresentation.build(
            from: result,
            definitions: [odoReq: odoDef]
        )

        XCTAssertTrue(presentation.isVisible)
        XCTAssertEqual(presentation.observedMetricCount, 5)
        XCTAssertEqual(presentation.excludedUnverifiedOrLocalCustomCount, 2)
        XCTAssertEqual(presentation.excludedOutOfRangeOrNonFiniteCount, 1)

        let current = presentation.batteryCurrentSection
        XCTAssertTrue(current.isVisible)
        XCTAssertEqual(current.unit, "A")
        XCTAssertEqual(current.minText, "-6.4 A")
        XCTAssertEqual(current.medianText, "+7.1 A")
        XCTAssertEqual(current.p95Text, "+15.0 A")
        XCTAssertEqual(current.maxText, "+15.2 A")
        XCTAssertEqual(current.latestText, "+8.5 A")
        XCTAssertEqual(current.medianGapText, "0.50 s")
        XCTAssertEqual(current.samplingNote, "実測中央サンプリング間隔 約 0.5 秒に基づく補間限界あり")

        XCTAssertEqual(presentation.batteryTemperatureSection.minText, "18.5 °C")
        XCTAssertEqual(presentation.batteryTemperatureSection.medianText, "26.8 °C")
        XCTAssertEqual(presentation.batteryTemperatureSection.p95Text, "30.9 °C")
        XCTAssertEqual(presentation.batteryTemperatureSection.maxText, "31.2 °C")
        XCTAssertEqual(presentation.batteryTemperatureSection.medianGapText, "15.0 s")

        XCTAssertEqual(presentation.batterySOCSection.medianText, "87.5 %")
        XCTAssertEqual(presentation.batterySOCSection.p95Text, "92.3 %")
        XCTAssertEqual(presentation.batterySOCSection.latestText, "88.0 %")
        XCTAssertEqual(presentation.alternatorDutySection.medianText, "65.0 %")
        XCTAssertEqual(presentation.alternatorDutySection.p95Text, "87.1 %")
        XCTAssertEqual(presentation.alternatorDutySection.medianGapText, "2 m 5 s")

        let odo = presentation.odometerSection
        XCTAssertTrue(odo.isVisible)
        XCTAssertEqual(odo.unit, "km")
        XCTAssertEqual(odo.sampleCount, 4)
        XCTAssertEqual(odo.startKilometersText, "12000.0 km")
        XCTAssertEqual(odo.endKilometersText, "12045.6 km")
        XCTAssertEqual(odo.deltaKilometersText, "45.6 km")
        XCTAssertTrue(odo.isMonotonicNonDecreasing)
        XCTAssertNil(odo.noticeKey)
        XCTAssertEqual(odo.medianGapText, "30.0 s")
        XCTAssertEqual(odo.firstObservedAt, baseDate)
        XCTAssertEqual(odo.lastObservedAt, baseDate.addingTimeInterval(90))
        XCTAssertEqual(odo.inspector?.pidItems.first?.revisionText, "rev.3")
        XCTAssertEqual(odo.inspector?.pidItems.first?.originKindKey, "analysis.inspector.origin.official_admin")

        verifyCatalogAndSafety(presentation)
    }

    /// オドメータ単調減少時（`"--"` かつ `non_monotonic` キー）と 1 点時（`"--"` かつ `insufficient_points` キー）を検証します。
    ///
    /// 責務: 不正な増分表示を抑止し、客観注記キー・単位フォールバック・`Snapshot` 経由構築が正しく機能することを確認します。
    func testOdometerNonMonotonicSinglePointAndSnapshotBuild() {
        let nonMonotonicOdo = makeOdometer(
            unit: "  ", start: 15_000.0, end: 14_992.0, delta: -8.0, isMonotonic: false,
            count: 3, medianGap: -5.0, maxGap: 20.0, lastOffset: 10,
            note: "実測中央サンプリング間隔 約 5.0 秒に基づく補間限界あり"
        )
        let nonMonotonicResult = ElectricalExtendedDiagnosticsResult(
            batteryCurrent: nil, batteryTemperature: nil, batterySOC: nil, alternatorDuty: nil,
            odometer: nonMonotonicOdo,
            excludedUnverifiedOrLocalCustomCount: 0, excludedOutOfRangeOrNonFiniteCount: 0
        )
        let snapshot = makeSnapshot(
            extendedDiagnostics: AnalysisWorkspaceExtendedSnapshot(electricalExtended: nonMonotonicResult)
        )
        let nonMonotonicPresentation = ElectricalExtendedAnalysisPresentation.build(from: snapshot)

        XCTAssertTrue(nonMonotonicPresentation.isVisible)
        XCTAssertEqual(nonMonotonicPresentation.observedMetricCount, 1)
        XCTAssertEqual(nonMonotonicPresentation.odometerSection.unit, "km")
        XCTAssertEqual(nonMonotonicPresentation.odometerSection.startKilometersText, "15000.0 km")
        XCTAssertEqual(nonMonotonicPresentation.odometerSection.endKilometersText, "14992.0 km")
        XCTAssertEqual(nonMonotonicPresentation.odometerSection.deltaKilometersText, "--")
        XCTAssertFalse(nonMonotonicPresentation.odometerSection.isMonotonicNonDecreasing)
        XCTAssertEqual(
            nonMonotonicPresentation.odometerSection.noticeKey,
            "analysis.phase4.electrical.odometer.non_monotonic"
        )
        XCTAssertEqual(nonMonotonicPresentation.odometerSection.medianGapText, "--")
        verifyCatalogAndSafety(nonMonotonicPresentation)

        let singlePointOdo = makeOdometer(
            unit: "km", start: 15_010.0, end: 15_010.0, delta: nil, isMonotonic: true,
            count: 1, medianGap: nil, maxGap: 5.0, lastOffset: 0, note: nil
        )
        let singlePointResult = ElectricalExtendedDiagnosticsResult(
            batteryCurrent: makeScalarSummary(key: .batteryCurrent, unit: "", values: [1.0], latest: nil, medianGap: nil),
            batteryTemperature: nil, batterySOC: nil, alternatorDuty: nil,
            odometer: singlePointOdo,
            excludedUnverifiedOrLocalCustomCount: 0, excludedOutOfRangeOrNonFiniteCount: 0
        )
        let singlePresentation = ElectricalExtendedAnalysisPresentation.build(from: singlePointResult)

        XCTAssertEqual(singlePresentation.observedMetricCount, 2)
        XCTAssertEqual(singlePresentation.batteryCurrentSection.unit, "A")
        XCTAssertEqual(singlePresentation.batteryCurrentSection.latestText, "--")
        XCTAssertEqual(singlePresentation.odometerSection.deltaKilometersText, "--")
        XCTAssertTrue(singlePresentation.odometerSection.isMonotonicNonDecreasing)
        XCTAssertEqual(
            singlePresentation.odometerSection.noticeKey,
            "analysis.phase4.electrical.odometer.insufficient_points"
        )
        verifyCatalogAndSafety(singlePresentation)
    }

    private func makeOdometer(
        unit: String, start: Double, end: Double, delta: Double?, isMonotonic: Bool,
        count: Int, medianGap: TimeInterval?, maxGap: TimeInterval, lastOffset: TimeInterval, note: String?
    ) -> ElectricalExtendedDiagnosticsResult.OdometerObservation {
        ElectricalExtendedDiagnosticsResult.OdometerObservation(
            unit: unit, startKilometers: start, endKilometers: end, deltaKilometers: delta,
            isMonotonicNonDecreasing: isMonotonic, sampleCount: count, medianGapSeconds: medianGap,
            maxGapSeconds: maxGap, samplingNote: note, firstObservedAt: baseDate,
            lastObservedAt: baseDate.addingTimeInterval(lastOffset), usedPIDs: [],
            evidence: makeEvidence(title: "analysis.electrical.extended.odometer.title", count: count)
        )
    }

    /// 全指標 0 件・`nil`・負除外件数時にセクション全体が非表示かつ `"--"` となることを検証します。
    ///
    /// 責務: `isVisible == false`、`observedMetricCount == 0`、および全下位セクションの非表示保証を確認します。
    func testHidesAllSectionsWhenEmptyOrZeroSamples() {
        let zeroOdo = ElectricalExtendedDiagnosticsResult.OdometerObservation(
            unit: "km",
            startKilometers: 0,
            endKilometers: 0,
            deltaKilometers: nil,
            isMonotonicNonDecreasing: true,
            sampleCount: 0,
            medianGapSeconds: nil,
            maxGapSeconds: 5.0,
            samplingNote: nil,
            firstObservedAt: baseDate,
            lastObservedAt: baseDate,
            usedPIDs: [],
            evidence: makeEvidence(title: "analysis.electrical.extended.odometer.title", count: 0)
        )
        let zeroStats = TelemetryMetricStatistics(
            median: 0, p95: 0, minimum: 0, maximum: 0, iqr: 0, mad: 0,
            sampleCount: 0, excludedOutOfRangeCount: 0, latestValue: nil
        )
        let zeroCurrent = ElectricalExtendedDiagnosticsResult.MetricSummary(
            canonicalMetricKey: .batteryCurrent,
            unit: "A",
            statistics: zeroStats,
            medianGapSeconds: nil,
            samplingNote: nil,
            usedPIDs: [],
            evidence: makeEvidence(title: "analysis.electrical.extended.battery_current.title", count: 0)
        )
        let emptyResult = ElectricalExtendedDiagnosticsResult(
            batteryCurrent: zeroCurrent,
            batteryTemperature: nil,
            batterySOC: nil,
            alternatorDuty: nil,
            odometer: zeroOdo,
            excludedUnverifiedOrLocalCustomCount: -1,
            excludedOutOfRangeOrNonFiniteCount: -2
        )

        let presentation = ElectricalExtendedAnalysisPresentation.build(from: emptyResult)

        XCTAssertFalse(presentation.isVisible)
        XCTAssertEqual(presentation.observedMetricCount, 0)
        XCTAssertEqual(presentation.excludedUnverifiedOrLocalCustomCount, 0)
        XCTAssertEqual(presentation.excludedOutOfRangeOrNonFiniteCount, 0)
        XCTAssertFalse(presentation.batteryCurrentSection.isVisible)
        XCTAssertEqual(presentation.batteryCurrentSection.medianText, "--")
        XCTAssertNil(presentation.batteryCurrentSection.inspector)
        XCTAssertFalse(presentation.batteryTemperatureSection.isVisible)
        XCTAssertFalse(presentation.batterySOCSection.isVisible)
        XCTAssertFalse(presentation.alternatorDutySection.isVisible)
        XCTAssertFalse(presentation.odometerSection.isVisible)
        XCTAssertEqual(presentation.odometerSection.startKilometersText, "--")
        XCTAssertEqual(presentation.odometerSection.deltaKilometersText, "--")
        XCTAssertNil(presentation.odometerSection.noticeKey)
        XCTAssertNil(presentation.odometerSection.inspector)
        XCTAssertTrue(presentation.collectValidationTexts().isEmpty)
    }

    /// `buildDynamicMetricsPresentation(from:)` が Tier 1 電装 5 指標・消費 PID・`.experimental`・`.localCustom`・`isDeprecated` を除外することを検証します。
    ///
    /// 責務: 二重除外と無効定義遮断のうえで、正当な電装 Tier 2 指標のみが残存し定義由来・改訂番号が付与されることを確認します。
    func testBuildDynamicMetricsPresentationExcludesTier1AndIneligibleItems() {
        let reqTempUsed = OBDPIDRequest(service: 0x22, pid: 0x1322, header: 0x7A2)
        let reqAltByDef = OBDPIDRequest(service: 0x22, pid: 0x1324, header: 0x7A2)
        let reqExp = OBDPIDRequest(service: 0x22, pid: 0x10B2, header: 0x7A2)
        let reqLocalByDef = OBDPIDRequest(service: 0x22, pid: 0x10F1, header: 0x7E0)
        let reqDeprecated = OBDPIDRequest(service: 0x21, pid: 0x02)
        let reqValidTier2 = OBDPIDRequest(service: 0x01, pid: 0x2F)

        let electricalExt = makeElectricalWithUsedPID(tempReq: reqTempUsed)
        let tier2Summary = CategoryDynamicMetricSummary(
            category: .electrical,
            items: [
                makeDynamicItem(req: OBDPIDRequest(service: 0x01, pid: 0x42), key: .batteryVoltage, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x01, pid: 0x46), key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x1321, header: 0x7A2), key: .batteryCurrent, origin: .officialAdmin),
                makeDynamicItem(req: reqTempUsed, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x1323, header: 0x7A2), key: .batterySOC, origin: .officialAdmin),
                makeDynamicItem(req: reqAltByDef, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x01, pid: 0xA6), key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2), key: .odometer, origin: .officialAdmin),
                makeDynamicItem(req: reqExp, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: OBDPIDRequest(service: 0x22, pid: 0x10F0, header: 0x7E0), key: nil, origin: .localCustom),
                makeDynamicItem(req: reqLocalByDef, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqDeprecated, key: nil, origin: .officialAdmin),
                makeDynamicItem(req: reqValidTier2, key: .fuelTankLevel, origin: .communityApproved, rev: 5)
            ],
            excludedExperimentalOrLocalCount: 3,
            excludedUnclassifiedCount: 1
        )
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            reqAltByDef: makeDef(reqAltByDef, key: .alternatorDuty, status: .verified, origin: .officialAdmin, rev: 1),
            reqExp: makeDef(reqExp, key: nil, status: .experimental, origin: .officialAdmin, rev: 1),
            reqLocalByDef: makeDef(reqLocalByDef, key: nil, status: .verified, origin: .localCustom, rev: 1),
            reqDeprecated: makeDef(reqDeprecated, key: nil, status: .verified, origin: .officialAdmin, rev: 2, isDeprecated: true),
            reqValidTier2: makeDef(reqValidTier2, key: .fuelTankLevel, status: .verified, origin: .communityApproved, rev: 5)
        ]

        let snapshot = makeSnapshot(
            extendedDiagnostics: AnalysisWorkspaceExtendedSnapshot(
                electricalExtended: electricalExt,
                dynamicMetricsByCategory: [.electrical: tier2Summary]
            ),
            resolvedDefinitions: definitions
        )

        let dynamic = ElectricalExtendedAnalysisPresentation.buildDynamicMetricsPresentation(from: snapshot)
        XCTAssertTrue(dynamic.isVisible)
        XCTAssertEqual(dynamic.tiles.map(\.hexCode), ["01 2F"])
        XCTAssertEqual(dynamic.tiles.first?.revisionLabel, "rev.5")
        XCTAssertEqual(dynamic.tiles.first?.originKindKey, "analysis.inspector.origin.community_approved")
        XCTAssertEqual(dynamic.tiles.first?.inspector.pidItems.first?.revisionText, "rev.5")
        XCTAssertEqual(dynamic.excludedExperimentalOrLocalCount, 3)
        XCTAssertEqual(dynamic.excludedUnclassifiedCount, 1)
        AnalysisPresentationTestFixtures.assertAllSafe(dynamic.tiles.flatMap { $0.inspector.collectValidationTexts() })
    }

    private func makeFullElectricalExtendedResult(odoRequest: OBDPIDRequest) -> ElectricalExtendedDiagnosticsResult {
        let current = makeScalarSummary(
            key: .batteryCurrent, unit: "A",
            values: [-6.4, 0.0, 14.2, 15.2], latest: 8.5, medianGap: 0.5,
            note: "実測中央サンプリング間隔 約 0.5 秒に基づく補間限界あり"
        )
        let temp = makeScalarSummary(
            key: .batteryTemperature, unit: "°C",
            values: [18.5, 24.0, 29.5, 31.2], latest: 30.0, medianGap: 15.0
        )
        let soc = makeScalarSummary(
            key: .batterySOC, unit: "%",
            values: [76.0, 84.0, 91.0, 92.5], latest: 88.0, medianGap: 10.0
        )
        let altDuty = makeScalarSummary(
            key: .alternatorDuty, unit: "%",
            values: [15.0, 48.0, 82.0, 88.0], latest: 52.0, medianGap: 125.0
        )
        let odo = ElectricalExtendedDiagnosticsResult.OdometerObservation(
            unit: "km",
            startKilometers: 12_000.0,
            endKilometers: 12_045.6,
            deltaKilometers: 45.6,
            isMonotonicNonDecreasing: true,
            sampleCount: 4,
            medianGapSeconds: 30.0,
            maxGapSeconds: 75.0,
            samplingNote: "実測中央サンプリング間隔 約 30.0 秒に基づく補間限界あり",
            firstObservedAt: baseDate,
            lastObservedAt: baseDate.addingTimeInterval(90),
            usedPIDs: [.init(request: odoRequest, label: "obd.pid.zd8.22.10E5.name")],
            evidence: makeEvidence(
                title: "analysis.electrical.extended.odometer.title",
                pids: [.init(request: odoRequest, label: "obd.pid.zd8.22.10E5.name")],
                count: 4
            )
        )
        return ElectricalExtendedDiagnosticsResult(
            batteryCurrent: current,
            batteryTemperature: temp,
            batterySOC: soc,
            alternatorDuty: altDuty,
            odometer: odo,
            excludedUnverifiedOrLocalCustomCount: 2,
            excludedOutOfRangeOrNonFiniteCount: 1
        )
    }

    private func makeScalarSummary(
        key: CanonicalMetricKey,
        unit: String,
        values: [Double],
        latest: Double?,
        medianGap: TimeInterval?,
        note: String? = nil
    ) -> ElectricalExtendedDiagnosticsResult.MetricSummary {
        let computed = TelemetryMetricStatistics.compute(from: values) ?? TelemetryMetricStatistics(
            median: 0, p95: 0, minimum: 0, maximum: 0, iqr: 0, mad: 0,
            sampleCount: 0, excludedOutOfRangeCount: 0, latestValue: nil
        )
        let stats = TelemetryMetricStatistics(
            median: computed.median,
            p95: computed.p95,
            minimum: computed.minimum,
            maximum: computed.maximum,
            iqr: computed.iqr,
            mad: computed.mad,
            sampleCount: computed.sampleCount,
            excludedOutOfRangeCount: 0,
            latestValue: latest
        )
        return ElectricalExtendedDiagnosticsResult.MetricSummary(
            canonicalMetricKey: key,
            unit: unit,
            statistics: stats,
            medianGapSeconds: medianGap,
            samplingNote: note,
            usedPIDs: [],
            evidence: makeEvidence(title: "analysis.electrical.extended.\(key.rawValue).title", count: stats.sampleCount)
        )
    }

    private func makeEvidence(
        title: String,
        pids: [CalculationEvidenceDescriptor.PIDReference] = [],
        count: Int
    ) -> CalculationEvidenceDescriptor {
        CalculationEvidenceDescriptor(
            title: title,
            usedPIDs: pids,
            formulaExpression: "median / p95",
            sampleCount: count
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

    private func makeElectricalWithUsedPID(tempReq: OBDPIDRequest) -> ElectricalExtendedDiagnosticsResult {
        let temp = ElectricalExtendedDiagnosticsResult.MetricSummary(
            canonicalMetricKey: .batteryTemperature,
            unit: "°C",
            statistics: TelemetryMetricStatistics.compute(from: [22.0, 25.0])!,
            medianGapSeconds: 5.0,
            samplingNote: nil,
            usedPIDs: [.init(request: tempReq, label: "obd.pid.temp")],
            evidence: makeEvidence(title: "analysis.electrical.extended.battery_temperature.title", count: 2)
        )
        return ElectricalExtendedDiagnosticsResult(
            batteryCurrent: nil, batteryTemperature: temp, batterySOC: nil,
            alternatorDuty: nil, odometer: nil,
            excludedUnverifiedOrLocalCustomCount: 0, excludedOutOfRangeOrNonFiniteCount: 0
        )
    }

    private func makeDynamicItem(
        req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        origin: OBDPIDOriginKind,
        rev: Int? = 1
    ) -> CategoryDynamicMetricItem {
        let ev = CalculationEvidenceDescriptor(
            title: "analysis.dynamic.electrical", usedPIDs: [.init(request: req, label: "obd.pid.electrical")],
            formulaExpression: "x = raw", sampleCount: 10,
            limitations: ["サンプリング間隔 1.0 s を確認済みです。"]
        )
        return CategoryDynamicMetricItem(
            id: req.formattedCode, request: req, canonicalMetricKey: key, category: .electrical,
            displayName: "analysis.dynamic.electrical", unit: "%", sampleCount: 10,
            minValue: 20, medianValue: 50, p95Value: 80, maxValue: 85, latestValue: 60,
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
            canonicalMetricKey: key?.rawValue, nameKey: "obd.pid.electrical",
            requiredByteCount: 1, formula: "A", unit: "%",
            minimumValue: 0, maximumValue: 100, verificationStatus: status,
            isDeprecated: isDeprecated, masterSource: .bundled, sourceURI: "t://elec",
            revision: rev, originKind: origin
        )
    }

    private func verifyCatalogAndSafety(_ presentation: ElectricalExtendedAnalysisPresentation) {
        var keys = [
            presentation.sectionTitleKey,
            presentation.batteryCurrentSection.titleKey,
            presentation.batteryTemperatureSection.titleKey,
            presentation.batterySOCSection.titleKey,
            presentation.alternatorDutySection.titleKey,
            presentation.odometerSection.titleKey
        ]
        if let noticeKey = presentation.odometerSection.noticeKey {
            keys.append(noticeKey)
        }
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
