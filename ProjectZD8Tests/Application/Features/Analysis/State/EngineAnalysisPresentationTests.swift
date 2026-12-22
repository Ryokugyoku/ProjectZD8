import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `EngineAnalysisPresentation`（#13 エンジン詳細）の純粋表示・Capability・整備分離・安全表現を検証します。
final class EngineAnalysisPresentationTests: XCTestCase {
    /// 正常系：全 5 サブ指標・エンジン型式・Bank2・O2 揺らぎ比・`ⓘ`・エンジン系整備分離を検証します。
    ///
    /// 責務: エンジン系統の数値整形・整備 4 ドメイン厳密分離・カタログ/安全表現検証を一貫確認します。
    func testBuildsFullEnginePresentationWithMaintenanceIsolation() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle(engineModel: "FA24")
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle)

        let presentation = EngineAnalysisPresentation.build(from: snapshot, vehicleProfile: vehicle)

        XCTAssertTrue(presentation.shouldShowEngineModel)
        XCTAssertEqual(presentation.engineModelDisplay, "FA24")
        XCTAssertTrue(presentation.hasAnyVisibleTelemetrySection)
        XCTAssertTrue(presentation.ltftSection.isVisible)
        XCTAssertTrue(presentation.ltftSection.shouldShowBank2)
        XCTAssertEqual(presentation.ltftSection.tendency, .weatherDominated)
        XCTAssertEqual(presentation.ltftSection.rawLTFTText, "+2.4 %")
        XCTAssertEqual(presentation.ltftSection.correctedLTFTText, "+4.8 %")
        XCTAssertTrue(presentation.warmIdleSection.isVisible)
        XCTAssertEqual(presentation.warmIdleSection.averageRPMText, "720 rpm")
        XCTAssertTrue(presentation.decelerationVacuumSection.isVisible)
        XCTAssertEqual(presentation.decelerationVacuumSection.minimumMAPText, "18.4 kPa")
        XCTAssertTrue(presentation.ignitionMarginSection.isVisible)
        XCTAssertTrue(presentation.oxygenSensorSection.isVisible)
        XCTAssertEqual(presentation.oxygenSensorSection.fluctuationRatioText, "0.18")

        // エンジン系整備分離（冷却・駆動・電装・ブレーキ・足回り・その他を混在させない）
        XCTAssertEqual(presentation.maintenanceSection.domain, .engine)
        XCTAssertEqual(
            presentation.maintenanceSection.dueItems.map(\.partID.rawValue),
            ["engine.lubrication.engine_oil"]
        )
        XCTAssertEqual(
            presentation.maintenanceSection.recordItems.compactMap(\.partNameKey),
            ["maintenance.catalog.part.engine.ignition.spark_plugs", "maintenance.catalog.part.engine.lubrication.engine_oil"]
        )

        verifyCatalogAndSafety(presentation)
    }

    /// Capability 駆動表示判定：未入力エンジン型式・未取得 PID・Bank2 不在・O2 不在が非表示になることを検証します。
    ///
    /// 責務: `engineModel` 空文字、MAP(`01/0B`) / O2 / 点火(`01/0E`) 非対応時に該当カードが非表示になることを確認します。
    func testCapabilityDrivenHidingForMissingEngineModelAndPIDs() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle(engineModel: "   ")
        let emptyEngine = AnalysisPresentationTestFixtures.makeEngineResult(
            hasLTFT: false,
            hasBank2: false,
            hasO2: false,
            sampleCount: 0
        )
        // RPM(01/0C) のみ対応（LTFT・MAP・点火・O2 非対応）
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicle,
            capabilities: [(0x01, 0x0C)],
            maintenance: .empty,
            engine: emptyEngine
        )

        let presentation = EngineAnalysisPresentation.build(from: snapshot, vehicleProfile: vehicle)

        XCTAssertFalse(presentation.shouldShowEngineModel)
        XCTAssertNil(presentation.engineModelDisplay)
        XCTAssertFalse(presentation.ltftSection.isVisible)
        XCTAssertFalse(presentation.ltftSection.shouldShowBank2)
        XCTAssertTrue(presentation.warmIdleSection.isVisible)
        XCTAssertFalse(presentation.warmIdleSection.hasData)
        XCTAssertFalse(presentation.decelerationVacuumSection.isVisible)
        XCTAssertFalse(presentation.ignitionMarginSection.isVisible)
        XCTAssertFalse(presentation.oxygenSensorSection.isVisible)
        XCTAssertTrue(presentation.maintenanceSection.isEmpty)

        verifyCatalogAndSafety(presentation)
    }

    /// 全 PID 非対応・全データ空時の完全非表示状態を検証します。
    ///
    /// 責務: `hasAnyVisibleTelemetrySection == false` となり、安全に空表示できることを確認します。
    func testAllSectionsHiddenWhenNoEngineCapabilitiesOrData() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle(engineModel: "")
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicle,
            capabilities: [],
            engine: AnalysisPresentationTestFixtures.makeEngineResult(
                hasLTFT: false,
                hasBank2: false,
                hasO2: false,
                sampleCount: 0
            )
        )

        let presentation = EngineAnalysisPresentation.build(from: snapshot, vehicleProfile: vehicle)

        XCTAssertFalse(presentation.hasAnyVisibleTelemetrySection)
    }

    /// LTFT 傾向全分岐・気象補正 OFF・`01/09`（Bank2）のみ対応・O2 `equivalenceRatio`（`λ` 単位）を検証します。
    ///
    /// 責務: 全 `LTFTAttributionTendency` の文言カタログ整合と `01/09` 単体対応/`λ` 表示分岐を確認します。
    func testLTFTTendenciesBank2OnlyWeatherOffAndEquivalenceRatioO2() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle(engineModel: "FA20")
        for tendency in EngineCombustionAnalysisResult.LTFTAttributionTendency.allCases {
            let ltft = EngineCombustionAnalysisResult.LTFTAirDensityAnalysis(
                rawLTFTPercent: 1.5,
                bank1LTFTPercent: nil,
                bank2LTFTPercent: 1.5,
                airDensityKilogramsPerCubicMeter: 1.2,
                weatherCorrectionPercent: nil,
                correctedLTFTDeviationPercent: nil,
                isWeatherCorrected: false,
                weatherCorrectedSampleCount: 0,
                uncorrectedSampleCount: 10,
                tendency: tendency,
                evidence: EngineCombustionEvidence.ltftDescriptor(hasBank2: true, sampleCount: 10, correctedCount: 0, uncorrectedCount: 10)
            )
            let o2 = EngineCombustionAnalysisResult.OxygenSensorFluctuationObservation(
                signalKind: .equivalenceRatio,
                upstreamStandardDeviation: 0.012,
                downstreamStandardDeviation: 0.004,
                fluctuationRatio: 0.33,
                upstreamSampleCount: 20,
                downstreamSampleCount: 20,
                evidence: EngineCombustionEvidence.o2FluctuationDescriptor(
                    signalKind: .equivalenceRatio,
                    usedPIDs: [
                        .init(request: OBDPIDRequest(service: 0x01, pid: 0x24), label: "obd.pid.01.24.name"),
                        .init(request: OBDPIDRequest(service: 0x01, pid: 0x25), label: "obd.pid.01.25.name")
                    ],
                    sampleCount: 40
                )
            )
            let base = AnalysisPresentationTestFixtures.makeEngineResult(hasLTFT: false, hasBank2: true, hasO2: false, sampleCount: 10)
            let engine = EngineCombustionAnalysisResult(
                analyzedSessionCount: 1,
                ltftAirDensity: ltft,
                warmIdle: base.warmIdle,
                decelerationVacuum: base.decelerationVacuum,
                ignitionMargin: base.ignitionMargin,
                oxygenSensorFluctuation: o2
            )
            let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(
                vehicle: vehicle,
                capabilities: [(0x01, 0x09)],
                engine: engine,
                filter: AnalysisWorkspaceFilter(period: .all, weather: .all, isWeatherCorrectionEnabled: false)
            )
            let presentation = EngineAnalysisPresentation.build(from: snapshot, vehicleProfile: vehicle)
            XCTAssertTrue(presentation.ltftSection.isVisible)
            XCTAssertTrue(presentation.ltftSection.shouldShowBank2)
            XCTAssertFalse(presentation.ltftSection.isWeatherCorrectionEnabled)
            XCTAssertEqual(presentation.ltftSection.tendency, tendency)
            XCTAssertEqual(presentation.oxygenSensorSection.signalKindKey, "analysis.engine.o2.signal.equivalence_ratio")
            XCTAssertEqual(presentation.oxygenSensorSection.upstreamStdDevText, "0.012 λ")
            verifyCatalogAndSafety(presentation)
        }
    }

    private func verifyCatalogAndSafety(_ presentation: EngineAnalysisPresentation) {
        var keys = [
            presentation.ltftSection.tendencyBadgeKey,
            presentation.ltftSection.tendencyDetailKey,
            presentation.maintenanceSection.titleKey,
            presentation.maintenanceSection.emptyMessageKey,
            presentation.ltftSection.inspector.titleKey,
            presentation.warmIdleSection.inspector.titleKey,
            presentation.decelerationVacuumSection.inspector.titleKey,
            presentation.ignitionMarginSection.inspector.titleKey
        ]
        if let o2Key = presentation.oxygenSensorSection.signalKindKey {
            keys.append(o2Key)
        }
        if let o2Inspector = presentation.oxygenSensorSection.inspector {
            keys.append(o2Inspector.titleKey)
        }

        var texts: [String] = []
        for key in keys {
            let ja = AnalysisPresentationTextCatalog.text(for: key, language: .ja)
            let en = AnalysisPresentationTextCatalog.text(for: key, language: .en)
            XCTAssertNotNil(ja, "未登録キー(ja): \(key)")
            XCTAssertNotNil(en, "未登録キー(en): \(key)")
            texts.append(contentsOf: [ja ?? "", en ?? ""])
        }
        texts.append(contentsOf: presentation.ltftSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.warmIdleSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.decelerationVacuumSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.ignitionMarginSection.inspector.collectValidationTexts())
        if let o2Inspector = presentation.oxygenSensorSection.inspector {
            texts.append(contentsOf: o2Inspector.collectValidationTexts())
        }
        texts.append(contentsOf: presentation.maintenanceSection.dueItems.flatMap { [$0.differenceTextJA, $0.differenceTextEN] })
        AnalysisPresentationTestFixtures.assertAllSafe(texts)
    }
}
