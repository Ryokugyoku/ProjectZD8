import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `ThermalAnalysisPresentation`（#14 熱マネジメント詳細）の純粋表示・オイル解決・Capability・整備分離を検証します。
final class ThermalAnalysisPresentationTests: XCTestCase {
    /// 正常系：整備記録由来オイル耐熱プリセット解決、`01/5C` 熱負荷指数 38.4 / 100、冷却回復、巡航水温、整備分離を検証します。
    ///
    /// 責務: 整備メタデータからの自動プリセット解決・帯別比率・`ⓘ` 根拠・熱系整備分離を確認します。
    func testBuildsFullThermalPresentationWithMaintenancePresetResolution() {
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle()
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle)
        let state = AnalysisWorkspaceState(phase: .loaded, selectedVehicleID: vehicle.id, vehicleProfile: vehicle, snapshot: snapshot)

        let presentation = ThermalAnalysisPresentation.build(from: state)
        XCTAssertNotNil(presentation)
        guard let presentation else { return }

        XCTAssertEqual(presentation.oilThresholdConfiguration.source, .maintenanceRecord)
        XCTAssertEqual(presentation.oilThresholdConfiguration.presetKind, .highViscosity)
        XCTAssertEqual(presentation.oilThresholdConfiguration.matchedViscosity, "5W-40")
        XCTAssertEqual(presentation.oilThresholdConfiguration.matchedStandard, "API SP")
        XCTAssertFalse(presentation.oilThresholdConfiguration.isManualOverride)

        XCTAssertTrue(presentation.oilThermalLoadSection.isVisible)
        XCTAssertTrue(presentation.oilThermalLoadSection.hasData)
        XCTAssertEqual(presentation.oilThermalLoadSection.formattedHeatLoadValue, "38.4")
        XCTAssertEqual(presentation.oilThermalLoadSection.heatLoadScaleText, "/ 100")
        XCTAssertEqual(presentation.oilThermalLoadSection.maximumOilTemperatureText, "118.4 °C")
        XCTAssertNotNil(presentation.oilThermalLoadSection.inspector)

        XCTAssertTrue(presentation.coldRunStressSection.isVisible)
        XCTAssertEqual(presentation.coldRunStressSection.eventCount, 1)
        XCTAssertTrue(presentation.coolingRecoverySection.isVisible)
        XCTAssertEqual(presentation.coolingRecoverySection.averageOilDropRateText, "1.6 °C/min")
        XCTAssertTrue(presentation.cruiseCoolantSection.isVisible)
        XCTAssertEqual(presentation.cruiseCoolantSection.tendency, .stableBand)

        // 熱系整備分離（共有 engine_oil + cooling のみ、ブレーキ・足回り・駆動・電装を含まない）
        XCTAssertEqual(presentation.maintenanceSection.domain, .thermalManagement)
        XCTAssertEqual(
            presentation.maintenanceSection.dueItems.map(\.partID.rawValue),
            ["engine.lubrication.engine_oil", "engine.cooling.coolant"]
        )
        XCTAssertEqual(
            presentation.maintenanceSection.recordItems.compactMap(\.partNameKey),
            ["maintenance.catalog.part.engine.lubrication.engine_oil", "maintenance.catalog.part.engine.cooling.radiator"]
        )

        verifyCatalogAndSafety(presentation)
    }

    /// 手動設定上書き・保存中/エラー表示、および `01/5C` 非対応時の Capability 駆動非表示を検証します。
    ///
    /// 責務: `01/5C` 非対応車両で油温熱負荷カードが非表示、手動設定時は `.userOverride` とエラーキーが露出することを確認します。
    func testManualOverrideAndCapabilityHidingWithoutOilTempPID() {
        let manualProfile = OilThermalThresholdProfile(
            warningTemperatureCelsius: 120,
            severeTemperatureCelsius: 132,
            coldRunThresholdCelsius: 72,
            sourcePresetKind: .custom
        )
        let vehicle = AnalysisPresentationTestFixtures.makeVehicle(
            preferences: VehicleAnalysisPreferences(oilThermalProfile: manualProfile)
        )
        let thermal = AnalysisPresentationTestFixtures.makeThermalResult(
            hasOilTemp: false,
            profile: manualProfile,
            sampleCount: 30,
            tendency: .overcoolingTendency
        )
        // 水温(01/05)のみ対応・油温(01/5C)非対応
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicle,
            capabilities: [(0x01, 0x05)],
            thermal: thermal
        )

        let presentation = ThermalAnalysisPresentation.build(
            from: snapshot,
            isSavingPreferences: true,
            preferencesFailureKey: "analysis.preferences.error.save_failed"
        )

        XCTAssertTrue(presentation.oilThresholdConfiguration.isManualOverride)
        XCTAssertEqual(presentation.oilThresholdConfiguration.source, .userOverride)
        XCTAssertEqual(presentation.oilThresholdConfiguration.warningThresholdText, "120.0 °C")
        XCTAssertTrue(presentation.oilThresholdConfiguration.isSavingPreferences)
        XCTAssertEqual(presentation.oilThresholdConfiguration.preferencesFailureKey, "analysis.preferences.error.save_failed")

        // 01/5C 非対応時は油温熱負荷セクション非表示、冷却回復の油温降下速度も nil
        XCTAssertFalse(presentation.oilThermalLoadSection.isVisible)
        XCTAssertNil(presentation.oilThermalLoadSection.inspector)
        XCTAssertTrue(presentation.coolingRecoverySection.isVisible)
        XCTAssertNil(presentation.coolingRecoverySection.averageOilDropRateText)
        XCTAssertEqual(presentation.cruiseCoolantSection.tendency, .overcoolingTendency)

        verifyCatalogAndSafety(presentation)
    }

    /// 01/5C 対応ありだが未計測（サンプル 0 件）時のフォールバック `ⓘ` インスペクター構築を検証します。
    ///
    /// 責務: スナップショット不在時の `build(from: state)` `nil` 返却と、対応 PID あり未計測時のプレースホルダー表示を確認します。
    func testIdleStateReturnsNilAndSupportedButEmptyOilLoadHasInspector() {
        XCTAssertNil(ThermalAnalysisPresentation.build(from: AnalysisWorkspaceState()))

        let vehicle = AnalysisPresentationTestFixtures.makeVehicle()
        let emptyThermal = AnalysisPresentationTestFixtures.makeThermalResult(hasOilTemp: false, sampleCount: 0)
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicle,
            capabilities: [(0x01, 0x5C)],
            maintenance: .empty,
            thermal: emptyThermal
        )

        let presentation = ThermalAnalysisPresentation.build(from: snapshot)
        XCTAssertEqual(presentation.oilThresholdConfiguration.source, .defaultStandard)
        XCTAssertTrue(presentation.oilThermalLoadSection.isVisible)
        XCTAssertFalse(presentation.oilThermalLoadSection.hasData)
        XCTAssertEqual(presentation.oilThermalLoadSection.formattedHeatLoadValue, "--")
        XCTAssertNotNil(presentation.oilThermalLoadSection.inspector)
        XCTAssertTrue(presentation.maintenanceSection.isEmpty)
        XCTAssertTrue(presentation.hasAnyVisibleTelemetrySection)

        for tendency in ThermalManagementAnalysisResult.CruiseCoolantTendency.allCases {
            let tResult = AnalysisPresentationTestFixtures.makeThermalResult(hasOilTemp: false, sampleCount: 10, tendency: tendency)
            let tSnap = AnalysisPresentationTestFixtures.makeSnapshot(vehicle: vehicle, capabilities: [(0x01, 0x05)], thermal: tResult)
            let tPres = ThermalAnalysisPresentation.build(from: tSnap)
            verifyCatalogAndSafety(tPres)
        }

        let noCapSnap = AnalysisPresentationTestFixtures.makeSnapshot(
            vehicle: vehicle,
            capabilities: [],
            maintenance: .empty,
            thermal: emptyThermal
        )
        let noCapPres = ThermalAnalysisPresentation.build(from: noCapSnap)
        XCTAssertFalse(noCapPres.hasAnyVisibleTelemetrySection)
    }

    private func verifyCatalogAndSafety(_ presentation: ThermalAnalysisPresentation) {
        var keys = [
            presentation.oilThresholdConfiguration.sourceBadgeKey,
            presentation.oilThresholdConfiguration.presetNameKey,
            presentation.cruiseCoolantSection.tendencyBadgeKey,
            presentation.cruiseCoolantSection.tendencyDetailKey,
            presentation.maintenanceSection.titleKey,
            presentation.coldRunStressSection.inspector.titleKey,
            presentation.coolingRecoverySection.inspector.titleKey,
            presentation.cruiseCoolantSection.inspector.titleKey
        ]
        if let oilInspector = presentation.oilThermalLoadSection.inspector {
            keys.append(oilInspector.titleKey)
        }
        if let errorKey = presentation.oilThresholdConfiguration.preferencesFailureKey {
            keys.append(errorKey)
        }

        var texts: [String] = []
        for key in keys {
            let ja = AnalysisPresentationTextCatalog.text(for: key, language: .ja)
            let en = AnalysisPresentationTextCatalog.text(for: key, language: .en)
            XCTAssertNotNil(ja, "未登録キー(ja): \(key)")
            XCTAssertNotNil(en, "未登録キー(en): \(key)")
            texts.append(contentsOf: [ja ?? "", en ?? ""])
        }
        if let oilInspector = presentation.oilThermalLoadSection.inspector {
            texts.append(contentsOf: oilInspector.collectValidationTexts())
        }
        texts.append(contentsOf: presentation.coldRunStressSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.coolingRecoverySection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.cruiseCoolantSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.maintenanceSection.dueItems.flatMap { [$0.differenceTextJA, $0.differenceTextEN] })
        AnalysisPresentationTestFixtures.assertAllSafe(texts)
    }
}
