import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `ElectricalAnalysisPresentation`（#17 電装・ヘルス詳細）の 3 ライン×外気温・切り分け・充電収支・MIL・整備分離を検証します。
final class ElectricalAnalysisPresentationTests: XCTestCase {
    /// 正常系：3 ライン×外気温帯・バッテリー vs オルタ切り分け・充電収支・MIL 記録・電装整備分離を検証します。
    ///
    /// 責務: 電圧整形・温度帯集計・MIL 0 km 記録・電装系整備 4 ドメイン分離・`ⓘ` 根拠・安全表現を確認します。
    func testBuildsFullElectricalPresentationWithMaintenanceIsolation() {
        let snapshot = AnalysisPresentationTestFixtures.makeSnapshot()

        let presentation = ElectricalAnalysisPresentation.build(from: snapshot)

        XCTAssertTrue(presentation.hasAnyVisibleTelemetrySection)
        XCTAssertTrue(presentation.voltageTrendSection.isVisible)
        XCTAssertTrue(presentation.voltageTrendSection.hasData)
        XCTAssertEqual(presentation.voltageTrendSection.formattedStabilityScore, "91")
        XCTAssertEqual(presentation.voltageTrendSection.overallStartingMinText, "11.40 V")
        XCTAssertEqual(presentation.voltageTrendSection.overallDrivingAvgText, "14.30 V")
        XCTAssertEqual(presentation.voltageTrendSection.sessionPoints.count, 1)
        XCTAssertEqual(presentation.voltageTrendSection.temperatureBandRows.count, 3)

        XCTAssertTrue(presentation.sourceIsolationSection.isVisible)
        XCTAssertEqual(presentation.sourceIsolationSection.batteryStatus, .stable)
        XCTAssertEqual(presentation.sourceIsolationSection.alternatorStatus, .stable)

        XCTAssertTrue(presentation.chargingBalanceSection.isVisible)
        XCTAssertEqual(presentation.chargingBalanceSection.status, .balanced)
        XCTAssertEqual(presentation.chargingBalanceSection.formattedBalanceScore, "84")
        XCTAssertEqual(presentation.chargingBalanceSection.adequateChargingPercentText, "91.7 %")

        XCTAssertTrue(presentation.diagnosticDistanceSection.isVisible)
        XCTAssertEqual(presentation.diagnosticDistanceSection.latestMILOnDistanceText, "0 km")
        XCTAssertEqual(presentation.diagnosticDistanceSection.latestClearedDistanceText, "420 km")
        XCTAssertEqual(presentation.diagnosticDistanceSection.statusKey, "analysis.electrical.mil.status.zero_observed")

        // 電装系整備分離（エンジンオイル・冷却・駆動・ブレーキ・足回りを含まない）
        XCTAssertEqual(presentation.maintenanceSection.domain, .electrical)
        XCTAssertEqual(
            presentation.maintenanceSection.dueItems.map(\.partID.rawValue),
            ["electrical.power.battery"]
        )
        XCTAssertEqual(
            presentation.maintenanceSection.recordItems.compactMap(\.partNameKey),
            ["maintenance.catalog.part.electrical.power.battery"]
        )

        verifyCatalogAndSafety(presentation)
    }

    /// Capability 駆動非表示および MIL 未取得 `nil` が `0 km` に丸められず `"--"` となることを検証します。
    ///
    /// 責務: `01/42`・`01/21`・`01/31` 非対応時は該当セクションが非表示になり、未取得距離が `"--"` となることを確認します。
    func testCapabilityHidingAndNilMILNotCoercedToZero() {
        let emptyElectrical = AnalysisPresentationTestFixtures.makeElectricalResult(
            sampleCount: 0,
            milOnKm: nil,
            clearedKm: nil
        )
        let snapshotNoPIDs = AnalysisPresentationTestFixtures.makeSnapshot(
            capabilities: [(0x01, 0x0C)],
            maintenance: .empty,
            electrical: emptyElectrical
        )

        let hiddenPresentation = ElectricalAnalysisPresentation.build(from: snapshotNoPIDs)
        XCTAssertFalse(hiddenPresentation.hasAnyVisibleTelemetrySection)
        XCTAssertFalse(hiddenPresentation.voltageTrendSection.isVisible)
        XCTAssertFalse(hiddenPresentation.sourceIsolationSection.isVisible)
        XCTAssertFalse(hiddenPresentation.chargingBalanceSection.isVisible)
        XCTAssertFalse(hiddenPresentation.diagnosticDistanceSection.isVisible)
        XCTAssertEqual(hiddenPresentation.diagnosticDistanceSection.latestMILOnDistanceText, "--")
        XCTAssertEqual(hiddenPresentation.diagnosticDistanceSection.statusKey, "analysis.electrical.mil.status.unavailable")
        XCTAssertTrue(hiddenPresentation.maintenanceSection.isEmpty)

        // 01/21 対応ありだがデータ未取得の場合
        let snapshotMILSupported = AnalysisPresentationTestFixtures.makeSnapshot(
            capabilities: [(0x01, 0x21)],
            electrical: emptyElectrical
        )
        let supportedEmpty = ElectricalAnalysisPresentation.build(from: snapshotMILSupported)
        XCTAssertTrue(supportedEmpty.diagnosticDistanceSection.isVisible)
        XCTAssertEqual(supportedEmpty.diagnosticDistanceSection.latestMILOnDistanceText, "--")
        XCTAssertEqual(supportedEmpty.diagnosticDistanceSection.latestClearedDistanceText, "--")

        // MIL > 0 km 観測時
        let positiveMIL = AnalysisPresentationTestFixtures.makeElectricalResult(sampleCount: 10, milOnKm: 15, clearedKm: 15)
        let positiveSnapshot = AnalysisPresentationTestFixtures.makeSnapshot(electrical: positiveMIL)
        let positivePresentation = ElectricalAnalysisPresentation.build(from: positiveSnapshot)
        XCTAssertEqual(positivePresentation.diagnosticDistanceSection.statusKey, "analysis.electrical.mil.status.positive_observed")
        XCTAssertEqual(positivePresentation.diagnosticDistanceSection.latestMILOnDistanceText, "15 km")

        verifyCatalogAndSafety(hiddenPresentation)
        verifyCatalogAndSafety(positivePresentation)
    }

    private func verifyCatalogAndSafety(_ presentation: ElectricalAnalysisPresentation) {
        var keys = [
            presentation.sourceIsolationSection.batteryStatusKey,
            presentation.sourceIsolationSection.batterySummaryKey,
            presentation.sourceIsolationSection.alternatorStatusKey,
            presentation.sourceIsolationSection.alternatorSummaryKey,
            presentation.chargingBalanceSection.statusKey,
            presentation.diagnosticDistanceSection.statusKey,
            presentation.maintenanceSection.titleKey,
            presentation.voltageTrendSection.inspector.titleKey,
            presentation.sourceIsolationSection.inspector.titleKey,
            presentation.chargingBalanceSection.inspector.titleKey,
            presentation.diagnosticDistanceSection.inspector.titleKey
        ]
        keys.append(contentsOf: presentation.voltageTrendSection.temperatureBandRows.map(\.bandTitleKey))

        var texts: [String] = []
        for key in keys {
            let ja = AnalysisPresentationTextCatalog.text(for: key, language: .ja)
            let en = AnalysisPresentationTextCatalog.text(for: key, language: .en)
            XCTAssertNotNil(ja, "未登録キー(ja): \(key)")
            XCTAssertNotNil(en, "未登録キー(en): \(key)")
            texts.append(contentsOf: [ja ?? "", en ?? ""])
        }
        texts.append(contentsOf: presentation.voltageTrendSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.sourceIsolationSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.chargingBalanceSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.diagnosticDistanceSection.inspector.collectValidationTexts())
        texts.append(contentsOf: presentation.maintenanceSection.dueItems.flatMap { [$0.differenceTextJA, $0.differenceTextEN] })
        AnalysisPresentationTestFixtures.assertAllSafe(texts)
    }
}
