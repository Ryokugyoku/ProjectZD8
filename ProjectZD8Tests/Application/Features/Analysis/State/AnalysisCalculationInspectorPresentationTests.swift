import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `AnalysisCalculationInspectorPresentation`・`AnalysisPresentationTextCatalog`・`AnalysisMetricFormatter` を検証します。
final class AnalysisCalculationInspectorPresentationTests: XCTestCase {
    /// `CalculationEvidenceDescriptor` からドメイン非依存プリミティブ項目群への変換を検証します。
    ///
    /// 責務: PID 16 進コード・気象項目キー・抽出条件・算出式・参考しきい値・`n`・限界事項が欠落なく変換されることを確認します。
    func testBuildsPrimitiveItemsFromCalculationEvidenceDescriptor() {
        let descriptor = CalculationEvidenceDescriptor(
            title: "analysis.thermal.oil_heat_load.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x5C), label: "obd.pid.01.5C.name"),
                .init(request: OBDPIDRequest(service: 0x21, pid: 0x17), label: "obd.pid.zd8.21.17.name")
            ],
            usedWeatherMetrics: [.temperatureCelsius, .pressureHectopascals],
            extractionConditions: ["有効油温サンプル全件抽出"],
            formulaExpression: "HeatLoadIndex = min(100, ...)",
            referenceThresholds: [
                .init(label: "設定注意帯下限", valueText: "115.0 °C")
            ],
            sampleCount: 128,
            limitations: ["客観的指標であり参考目安です。"]
        )

        let inspector = AnalysisCalculationInspectorPresentation.build(from: descriptor)

        XCTAssertEqual(inspector.titleKey, "analysis.thermal.oil_heat_load.title")
        XCTAssertEqual(inspector.pidItems.map(\.hexCode), ["01/5C", "21/17"])
        XCTAssertEqual(inspector.pidItems.map(\.labelKey), ["obd.pid.01.5C.name", "obd.pid.zd8.21.17.name"])
        XCTAssertEqual(
            inspector.weatherMetricKeys,
            ["analysis.weather_metric.temperatureCelsius", "analysis.weather_metric.pressureHectopascals"]
        )
        XCTAssertEqual(inspector.extractionConditions, ["有効油温サンプル全件抽出"])
        XCTAssertEqual(inspector.formulaExpression, "HeatLoadIndex = min(100, ...)")
        XCTAssertEqual(inspector.referenceThresholds.first?.label, "設定注意帯下限")
        XCTAssertEqual(inspector.referenceThresholds.first?.valueText, "115.0 °C")
        XCTAssertEqual(inspector.sampleCount, 128)
        XCTAssertEqual(inspector.sampleCountText, "n = 128")
        XCTAssertTrue(inspector.hasPIDs)
        XCTAssertTrue(inspector.hasWeatherMetrics)
        XCTAssertTrue(inspector.hasExtractionConditions)
        XCTAssertTrue(inspector.hasReferenceThresholds)
        XCTAssertTrue(inspector.hasLimitations)
        AnalysisPresentationTestFixtures.assertAllSafe(inspector.collectValidationTexts())
    }

    /// 空の記述子および負値サンプル数に対する安全境界を検証します。
    ///
    /// 責務: 空配列フラグがすべて `false` になり、負のサンプル数が 0 に丸められることを確認します。
    func testHandlesEmptyDescriptorSafely() {
        let descriptor = CalculationEvidenceDescriptor(
            title: "analysis.empty",
            formulaExpression: "x = 0",
            sampleCount: -10
        )

        let inspector = AnalysisCalculationInspectorPresentation.build(from: descriptor)

        XCTAssertEqual(inspector.sampleCount, 0)
        XCTAssertEqual(inspector.sampleCountText, "n = 0")
        XCTAssertFalse(inspector.hasPIDs)
        XCTAssertFalse(inspector.hasWeatherMetrics)
        XCTAssertFalse(inspector.hasExtractionConditions)
        XCTAssertFalse(inspector.hasReferenceThresholds)
        XCTAssertFalse(inspector.hasLimitations)
    }

    /// `AnalysisPresentationTextCatalog` の全 `ja` / `en` エントリが禁止表現を含まないことを検証します。
    ///
    /// 責務: 6 画面で参照する全文言（重複キー不在・空文字不在・`SessionAnalysisSafetyValidator` 0 違反）を保証します。
    func testTextCatalogEntriesPassSafetyValidatorInJapaneseAndEnglish() {
        let entries = AnalysisPresentationTextCatalog.allEntries
        XCTAssertFalse(entries.isEmpty)
        XCTAssertEqual(Set(entries.map(\.key)).count, entries.count, "重複ローカライズキーが存在します")

        for entry in entries {
            XCTAssertFalse(entry.ja.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(entry.key) ja が空")
            XCTAssertFalse(entry.en.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(entry.key) en が空")
            XCTAssertEqual(AnalysisPresentationTextCatalog.text(for: entry.key, language: .ja), entry.ja)
            XCTAssertEqual(AnalysisPresentationTextCatalog.text(for: entry.key, language: .en), entry.en)
        }
        XCTAssertNil(AnalysisPresentationTextCatalog.text(for: "nonexistent.key", language: .ja))

        let allTexts = entries.flatMap { [$0.ja, $0.en] }
        AnalysisPresentationTestFixtures.assertAllSafe(allTexts)
    }

    /// `AnalysisMetricFormatter` の境界値（`nil` / `NaN` / 負ゼロ / 時間 / バイト表記）を検証します。
    ///
    /// 責務: 非有限値や負ゼロが安全な表示文字列へ整形されることを確認します。
    func testMetricFormatterBoundaryCases() {
        XCTAssertEqual(AnalysisMetricFormatter.scoreText(nil), "--")
        XCTAssertEqual(AnalysisMetricFormatter.scoreText(.nan), "--")
        XCTAssertEqual(AnalysisMetricFormatter.scoreText(92.4, fractionDigits: 0), "92")
        XCTAssertEqual(AnalysisMetricFormatter.percentText(nil), "--")
        XCTAssertEqual(AnalysisMetricFormatter.percentText(1.5), "100 %")
        XCTAssertEqual(AnalysisMetricFormatter.signedPercentText(-0.01, fractionDigits: 1), "0.0 %")
        XCTAssertEqual(AnalysisMetricFormatter.signedPercentText(0.01, fractionDigits: 1), "0.0 %")
        XCTAssertEqual(AnalysisMetricFormatter.signedPercentText(-0.06, fractionDigits: 1), "-0.1 %")
        XCTAssertEqual(AnalysisMetricFormatter.signedPercentText(3.26, fractionDigits: 1), "+3.3 %")
        XCTAssertEqual(AnalysisMetricFormatter.unitTextOrDash(.infinity, unit: "km"), "--")
        XCTAssertNil(AnalysisMetricFormatter.signedUnitText(nil, unit: "rpm"))
        XCTAssertEqual(AnalysisMetricFormatter.signedUnitText(0.01, unit: "km/L", fractionDigits: 1), "0.0 km/L")
        XCTAssertEqual(AnalysisMetricFormatter.signedUnitText(-0.01, unit: "km/L", fractionDigits: 1), "0.0 km/L")
        XCTAssertEqual(AnalysisMetricFormatter.signedUnitText(0.06, unit: "km/L", fractionDigits: 1), "+0.1 km/L")
        XCTAssertEqual(AnalysisMetricFormatter.durationText(-5), "0 s")
        XCTAssertEqual(AnalysisMetricFormatter.durationText(45), "45 s")
        XCTAssertEqual(AnalysisMetricFormatter.durationText(120), "2 m")
        XCTAssertEqual(AnalysisMetricFormatter.durationText(150), "2 m 30 s")
        XCTAssertEqual(AnalysisMetricFormatter.durationText(3_600), "1 h")
        XCTAssertEqual(AnalysisMetricFormatter.durationText(3_900), "1 h 5 m")
        XCTAssertFalse(AnalysisMetricFormatter.byteCountText(0).isEmpty)
        XCTAssertFalse(AnalysisMetricFormatter.byteCountText(2_400_000).isEmpty)
    }

    /// 整備ケア単純差フォーマットと全作業種別キーの網羅性を検証します。
    ///
    /// 責務: 距離・日数超過および目標未入力時、さらに全 `MaintenanceWorkType` の表示キーが禁止表現を含まないことを確認します。
    func testMaintenanceCareFormattingAndWorkTypes() {
        let overdueDays = AnalysisPresentationTestFixtures.makeDueItem(
            partID: "engine.cooling.thermostat",
            remainingKm: nil,
            remainingDays: -7,
            level: .overdue
        )
        let targetOnly = AnalysisPresentationTestFixtures.makeDueItem(
            partID: "engine.intake.air_filter",
            remainingKm: nil,
            remainingDays: nil,
            level: .ok
        )
        let records = [
            AnalysisPresentationTestFixtures.makeRecordItem(partID: "engine.assembly.engine", workType: .unitSwap, spec: nil),
            AnalysisPresentationTestFixtures.makeRecordItem(partID: "engine.top_end.cylinder_head", workType: .overhaul, spec: nil),
            AnalysisPresentationTestFixtures.makeRecordItem(partID: "engine.intake.throttle", workType: .installation, spec: nil),
            AnalysisPresentationTestFixtures.makeRecordItem(partID: "engine.fuel.injectors", workType: .troubleshooting, spec: nil)
        ]
        let summary = AnalysisMaintenanceSummary(
            dueItems: [overdueDays, targetOnly],
            recordItems: records,
            latestEngineOilMetadata: nil
        )

        let items = AnalysisMaintenanceCarePresentation.representativeCareItems(from: summary)
        XCTAssertEqual(items[0].differenceTextJA, "設定目安から 約 7 日超過")
        XCTAssertEqual(items[1].differenceTextJA, "設定目安あり")
        AnalysisPresentationTestFixtures.assertAllSafe(items.flatMap { [$0.differenceTextJA, $0.differenceTextEN] })

        let engineSection = AnalysisMaintenanceCarePresentation.domainSection(for: .engine, from: summary)
        XCTAssertEqual(engineSection.recordItems.map(\.workTypeKey), [
            "maintenance.work_type.unit_swap",
            "maintenance.work_type.overhaul",
            "maintenance.work_type.installation",
            "maintenance.work_type.troubleshooting"
        ])
    }

    /// 算出根拠インスペクターが `PIDReference` または `definitions` 辞書から定義リビジョン・採用ソース・16 進 DID を補完することを検証します。
    ///
    /// 責務: 等幅シアンリビジョン文字列（`rev.X`）、`.bundled` / `.cloudkitPublic` キー、および `ref` 側優先の補完を確認します。
    func testBuildsDefinitionRevisionSourceKeysAndExtendedHexCodes() {
        let stdReq = OBDPIDRequest(service: 0x01, pid: 0x5C)
        let extReq = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let missingReq = OBDPIDRequest(service: 0x21, pid: 0x17)

        let stdDef = OBDPIDDefinition(
            service: 0x01, pid: 0x5C, nameKey: "obd.pid.01.5C.name",
            requiredByteCount: 1, formula: "A-40", unit: "°C",
            minimumValue: nil, maximumValue: nil,
            masterSource: .bundled, sourceURI: "t://std", revision: 2
        )
        let extDef = OBDPIDDefinition(
            service: 0x22, pid: 0x10D2, header: 0x7A3, vehicleModelCode: "ZD8",
            nameKey: "obd.pid.22.10D2.name",
            requiredByteCount: 1, formula: "A-40", unit: "°C",
            minimumValue: nil, maximumValue: nil,
            masterSource: .bundled, sourceURI: "t://ext", revision: 1
        )
        let descriptor = CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.atf.title",
            usedPIDs: [
                .init(request: stdReq, label: "obd.pid.01.5C.name"),
                .init(
                    request: extReq,
                    label: "obd.pid.22.10D2.name",
                    definitionRevision: 5,
                    masterSource: .cloudkitPublic
                ),
                .init(request: missingReq, label: "obd.pid.21.17.name")
            ],
            formulaExpression: "ATF = A - 40",
            sampleCount: 10
        )

        let presentation = AnalysisCalculationInspectorPresentation.build(
            from: descriptor,
            definitions: [stdReq: stdDef, extReq: extDef]
        )

        XCTAssertEqual(presentation.pidItems.count, 3)
        XCTAssertEqual(presentation.pidItems[0].hexCode, "01/5C")
        XCTAssertEqual(presentation.pidItems[0].definitionRevision, 2)
        XCTAssertEqual(presentation.pidItems[0].revisionText, "rev.2")
        XCTAssertEqual(presentation.pidItems[0].masterSourceKey, "analysis.inspector.source.bundled")

        XCTAssertEqual(presentation.pidItems[1].hexCode, "7A3 / 22 10D2")
        XCTAssertEqual(presentation.pidItems[1].definitionRevision, 5)
        XCTAssertEqual(presentation.pidItems[1].revisionText, "rev.5")
        XCTAssertEqual(presentation.pidItems[1].masterSourceKey, "analysis.inspector.source.cloudkit_public")

        XCTAssertEqual(presentation.pidItems[2].hexCode, "21/17")
        XCTAssertNil(presentation.pidItems[2].definitionRevision)
        XCTAssertNil(presentation.pidItems[2].revisionText)
        XCTAssertNil(presentation.pidItems[2].masterSourceKey)
    }
}
