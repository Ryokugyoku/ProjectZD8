import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `DrivetrainAnalysisPresentation`（#15 駆動・ミッション詳細）の有段/CVT・電スロ・`0x21/0x17` Capability・整備分離を検証します。
final class DrivetrainAnalysisPresentationTests: XCTestCase {
    /// 正常系（有段）：0.5 秒ギア段集計・ギア比設定表示・電スロ・AT 油温 `21/17`・駆動系整備分離を検証します。
    ///
    /// 責務: 有段モードの全指標整形・`drivetrain.other.other` 除外・`ⓘ` 根拠・安全表現を確認します。
    func testBuildsSteppedDrivetrainWithATFAndMaintenanceIsolation() throws {
        let txProfile = TransmissionAnalysisProfile(
            mode: .stepped,
            finalDriveRatio: 4.100,
            gearRatios: [3.626, 2.188, 1.541],
            tireCircumferenceMeters: 1.985,
            presetCode: "ZD8_MT"
        )
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle(
            preferences: VehicleAnalysisPreferences(transmissionProfile: txProfile)
        )
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle)
        let state = AnalysisWorkspaceState(phase: .loaded, selectedVehicleID: vehicle.id, vehicleProfile: vehicle, snapshot: snapshot)

        let presentation = try XCTUnwrap(DrivetrainAnalysisPresentation.build(from: state))

        XCTAssertEqual(presentation.transmissionModeSection.effectiveKind, .stepped)
        XCTAssertEqual(presentation.transmissionModeSection.configuredGearRatiosText, "3.626 / 2.188 / 1.541")
        XCTAssertEqual(presentation.transmissionModeSection.configuredFinalDriveText, "4.100")
        XCTAssertEqual(presentation.transmissionModeSection.configuredTireCircumferenceText, "1.985 m")

        let stepped = try XCTUnwrap(presentation.steppedSection)
        XCTAssertNil(presentation.cvtSection)
        XCTAssertEqual(stepped.totalShiftCount, 28)
        XCTAssertEqual(stepped.shiftsPerMinuteText, "3.5 /min")
        XCTAssertEqual(stepped.gearRows.map(\.gearLabel), ["1st", "3rd"])
        XCTAssertEqual(stepped.gearRows[0].usagePercentText, "25.0 %")

        XCTAssertTrue(presentation.throttleResponseSection.isVisible)
        XCTAssertEqual(presentation.throttleResponseSection.averageLagText, "0.16 s")
        XCTAssertTrue(presentation.atfTemperatureSection.isVisible)
        XCTAssertEqual(presentation.atfTemperatureSection.maxTemperatureText, "102.5 °C")

        // 駆動系整備分離（drivetrain.other.other・エンジン・冷却・ブレーキ・足回りを含めない）
        XCTAssertEqual(presentation.maintenanceSection.domain, .drivetrain)
        XCTAssertEqual(
            presentation.maintenanceSection.dueItems.map(\.partID.rawValue),
            ["drivetrain.transmission.fluid"]
        )
        XCTAssertEqual(
            presentation.maintenanceSection.recordItems.compactMap(\.partNameKey),
            ["maintenance.catalog.part.drivetrain.differential.oil"]
        )

        verifyCatalogAndSafety(presentation)
    }

    /// CVT モード（連続レシオ・張り付き・巡航回転数ドリフト）および AT 油温 `21/17` / 電スロ非対応時の非表示を検証します。
    ///
    /// 責務: `21/17` 非対応 MT 車等で AT 油温セクションが非表示になり、CVT 巡航ドリフトが正しく表示されることを確認します。
    func testCVTModeAndCapabilityHidingForUnsupportedATFAndThrottle() throws {
        XCTAssertNil(DrivetrainAnalysisPresentation.build(from: AnalysisWorkspaceState()))

        let vehicle = AnalysisPresentationTestFixtures.makeVehicle()
        let cvtResult = AnalysisPresentationTestFixtures.makeDrivetrainResult(
            kind: .cvt,
            hasThrottle: false,
            hasATF: false
        )
        // RPM(01/0C)・車速(01/0D)のみ対応、21/17 および電スロ PID 非対応
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicle,
            capabilities: [(0x01, 0x0C), (0x01, 0x0D)],
            drivetrain: cvtResult
        )

        let presentation = DrivetrainAnalysisPresentation.build(from: snapshot, vehicleProfile: vehicle)

        XCTAssertNil(presentation.steppedSection)
        let cvt = try XCTUnwrap(presentation.cvtSection)
        XCTAssertEqual(cvt.minimumRatioText, "14.50")
        XCTAssertEqual(cvt.maximumRatioText, "38.20")
        XCTAssertEqual(cvt.medianRatioText, "26.40")
        XCTAssertEqual(cvt.ratioStickingPercentText, "12.0 %")
        XCTAssertEqual(cvt.stickingStatusKey, "analysis.drivetrain.cvt.sticking_stable")
        XCTAssertEqual(cvt.cruiseDrift?.speedBandText, "60 - 70 km/h")
        XCTAssertEqual(cvt.cruiseDrift?.previousDeltaRPMText, "+170 rpm")
        XCTAssertEqual(cvt.cruiseDrift?.observationKey, "analysis.drivetrain.cvt.drift_notable")

        // Capability 非対応のため電スロと AT 油温は非表示
        XCTAssertFalse(presentation.throttleResponseSection.isVisible)
        XCTAssertNil(presentation.throttleResponseSection.inspector)
        XCTAssertFalse(presentation.atfTemperatureSection.isVisible)
        XCTAssertNil(presentation.atfTemperatureSection.inspector)
        verifyCatalogAndSafety(presentation)
    }

    /// 2nd/4th ギア序数・クラスタ自動推定・暫定判定ステータスを検証します。
    ///
    /// 責務: 自動クラスタ推定時と暫定判定ラベル・序数ラベルの整合を確認します。
    func testClusteredSteppedRatiosAndGearOrdinals() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle()
        let baseResult = AnalysisPresentationTestFixtures.makeDrivetrainResult(kind: .cvt, hasThrottle: false, hasATF: false)
        let clusteredStepped = DrivetrainAnalysisResult(
            requestedMode: .auto,
            effectiveTransmissionKind: .stepped,
            isClassificationConfident: false,
            sessionCount: 1,
            validDrivingWindowCount: 10,
            validDrivingDurationSeconds: 5,
            steppedResult: DrivetrainSteppedAnalysisResult(
                gearSummaries: [
                    .init(
                        gearNumber: 2,
                        referenceRatio: 2.1,
                        isConfiguredGearRatio: false,
                        durationSeconds: 2,
                        usageRatio: 0.5,
                        averageRPM: 2_000,
                        minimumRPM: 1_500,
                        maximumRPM: 2_500,
                        windowCount: 4
                    ),
                    .init(
                        gearNumber: 4,
                        referenceRatio: 1.0,
                        isConfiguredGearRatio: false,
                        durationSeconds: 2,
                        usageRatio: 0.5,
                        averageRPM: 2_000,
                        minimumRPM: 1_500,
                        maximumRPM: 2_500,
                        windowCount: 4
                    )
                ],
                totalShiftCount: 1,
                shiftsPerMinute: 2.0,
                ratioSource: .clusteredPeaks,
                evidence: baseResult.classificationEvidence
            ),
            cvtResult: nil,
            throttleResponse: nil,
            atfTemperature: nil,
            classificationEvidence: baseResult.classificationEvidence
        )
        let clusteredSnap = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle, drivetrain: clusteredStepped)
        let clusteredPres = DrivetrainAnalysisPresentation.build(from: clusteredSnap, vehicleProfile: vehicle)
        XCTAssertEqual(clusteredPres.steppedSection?.gearRows.map(\.gearLabel), ["2nd", "4th"])
        XCTAssertEqual(clusteredPres.transmissionModeSection.classificationStatusKey, "analysis.drivetrain.classification.auto_tentative")

        verifyCatalogAndSafety(clusteredPres)
    }

    /// `at_fluid_temperature` 共通指標 Capability（`supportedCanonicalMetricKeys` および `resolvedDefinitions` 経由）で
    /// AT 油温セクションの表示可否が制御されることを検証します。
    ///
    /// 責務: `0x21 0x17` 非対応でも `0x22 0x10D2` 対応時に `atfTemperatureSection.isVisible` が真になることを確認します。
    func testATFSectionVisibilityViaCanonicalMetricCapability() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle()
        let baseResult = AnalysisPresentationTestFixtures.makeDrivetrainResult(kind: .cvt, hasThrottle: false, hasATF: false)
        let extReq = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let extDef = OBDPIDDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
            nameKey: "obd.pid.22.10D2.name", requiredByteCount: 1, formula: "A-40", unit: "°C",
            minimumValue: -40, maximumValue: 215, sourceURI: "t://ext", revision: 1
        )
        let baseSnapshot = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle)
        let capSnapshot = AnalysisWorkspaceSnapshot(
            vehicleID: vehicle.id,
            totalVehicleSessionCount: 1,
            filteredSessionCount: 1,
            analyzedSessionCount: 1,
            pendingDownloadEstimate: .init(targetSessionIDs: [], totalEstimatedBytes: 0),
            appliedFilter: .default,
            oilThermalResolution: baseSnapshot.oilThermalResolution,
            hubSummary: baseSnapshot.hubSummary,
            engineCombustion: baseSnapshot.engineCombustion,
            thermalManagement: baseSnapshot.thermalManagement,
            drivetrain: baseResult,
            drivingBehavior: baseSnapshot.drivingBehavior,
            electricalHealth: baseSnapshot.electricalHealth,
            environmentAggregate: baseSnapshot.environmentAggregate,
            roadRegulationSummary: .empty,
            maintenanceSummary: .empty,
            vehicleCapabilities: [
                VehiclePIDCapability(vehicleID: vehicle.id, request: extReq, isCollectionEnabled: true, discoveredAt: Date())
            ],
            resolvedDefinitions: [extReq: extDef],
            supportedCanonicalMetricKeys: ["  "],
            computedAt: Date()
        )
        let presFromDef = DrivetrainAnalysisPresentation.build(from: capSnapshot, vehicleProfile: vehicle)
        XCTAssertTrue(capSnapshot.supportsCanonicalMetric(.atFluidTemperature))
        XCTAssertTrue(presFromDef.atfTemperatureSection.isVisible)
        XCTAssertFalse(presFromDef.atfTemperatureSection.hasData)
    }

    private func verifyCatalogAndSafety(_ presentation: DrivetrainAnalysisPresentation) {
        var keys = [
            presentation.transmissionModeSection.requestedModeKey,
            presentation.transmissionModeSection.effectiveKindKey,
            presentation.transmissionModeSection.classificationStatusKey,
            presentation.transmissionModeSection.inspector.titleKey,
            presentation.maintenanceSection.titleKey
        ]
        var texts: [String] = []
        texts.append(contentsOf: presentation.transmissionModeSection.inspector.collectValidationTexts())

        if let stepped = presentation.steppedSection {
            keys.append(contentsOf: [stepped.ratioSourceKey, stepped.inspector.titleKey])
            texts.append(contentsOf: stepped.inspector.collectValidationTexts())
        }
        if let cvt = presentation.cvtSection {
            keys.append(contentsOf: [cvt.ratioUnitKey, cvt.stickingStatusKey, cvt.inspector.titleKey])
            if let drift = cvt.cruiseDrift {
                keys.append(drift.observationKey)
            }
            texts.append(contentsOf: cvt.inspector.collectValidationTexts())
        }
        if let inspector = presentation.throttleResponseSection.inspector {
            keys.append(inspector.titleKey)
            texts.append(contentsOf: inspector.collectValidationTexts())
        }
        if let inspector = presentation.atfTemperatureSection.inspector {
            keys.append(inspector.titleKey)
            texts.append(contentsOf: inspector.collectValidationTexts())
        }
        for key in keys {
            let ja = AnalysisPresentationTextCatalog.text(for: key, language: .ja)
            let en = AnalysisPresentationTextCatalog.text(for: key, language: .en)
            XCTAssertNotNil(ja, "未登録キー(ja): \(key)")
            XCTAssertNotNil(en, "未登録キー(en): \(key)")
            texts.append(contentsOf: [ja ?? "", en ?? ""])
        }
        texts.append(contentsOf: presentation.maintenanceSection.dueItems.flatMap { [$0.differenceTextJA, $0.differenceTextEN] })
        AnalysisPresentationTestFixtures.assertAllSafe(texts)
    }
}
