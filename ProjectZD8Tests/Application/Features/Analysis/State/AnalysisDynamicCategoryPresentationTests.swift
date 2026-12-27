import Foundation
@testable import ProjectZD8
import XCTest
import ZD8Domain

/// `AnalysisDynamicCategoryPresentation`（Tier 2 汎用動的指標セクション）の表示変換・0 件非表示・`rev.X`・`originKind`・`ⓘ` 根拠を検証します。
final class AnalysisDynamicCategoryPresentationTests: XCTestCase {
    /// `summary == nil` または空サマリー／`.localCustom` のみの場合は `isVisible == false` となることを検証します。
    ///
    /// 責務: 0 件時および端末独自定義除外後に空セクションを出さない境界条件と除外件数引き継ぎを確認します。
    func testNilAndEmptyOrLocalCustomOnlySummariesAreHidden() {
        let nilPres = AnalysisDynamicCategoryPresentation.build(from: nil)
        XCTAssertNil(nilPres.category)
        XCTAssertFalse(nilPres.isVisible)
        XCTAssertTrue(nilPres.tiles.isEmpty)
        XCTAssertEqual(nilPres.sectionTitleKey, AnalysisDynamicCategoryPresentation.defaultSectionTitleKey)
        XCTAssertEqual(nilPres.sectionSubtitleKey, AnalysisDynamicCategoryPresentation.defaultSectionSubtitleKey)
        XCTAssertEqual(nilPres.excludedExperimentalOrLocalCount, 0)
        XCTAssertEqual(nilPres.excludedUnclassifiedCount, 0)

        let localOnlyItem = makeDynamicItem(
            id: "22 1200",
            request: OBDPIDRequest(service: 0x22, pid: 0x1200, header: 0x7E0),
            category: .engine,
            originKind: .localCustom,
            revision: 1
        )
        let localOnlySummary = CategoryDynamicMetricSummary(
            category: .engine,
            items: [localOnlyItem],
            excludedExperimentalOrLocalCount: 3,
            excludedUnclassifiedCount: 2
        )
        let localPres = AnalysisDynamicCategoryPresentation.build(from: localOnlySummary)
        XCTAssertEqual(localPres.category, .engine)
        XCTAssertFalse(localPres.isVisible)
        XCTAssertTrue(localPres.tiles.isEmpty)
        XCTAssertEqual(localPres.excludedExperimentalOrLocalCount, 3)
        XCTAssertEqual(localPres.excludedUnclassifiedCount, 2)
    }

    /// 正常系：公式・コミュニティ定義の統計値整形・`rev.X`・`originKindKey`・`ⓘ` 算出根拠を検証します。
    ///
    /// 責務: 16 進コード・数値＋単位・`n = X`・中央間隔（`<10s` / `10..<60s` / `>=60s`）・インスペクター補完と安全表現を確認します。
    func testBuildsTilesWithStatisticsRevisionOriginAndInspector() throws {
        let reqOfficial = OBDPIDRequest(service: 0x22, pid: 0x110A, header: 0x7E0)
        let reqCommunity = OBDPIDRequest(service: 0x01, pid: 0x4E)
        let reqMinuteGap = OBDPIDRequest(service: 0x22, pid: 0x110B, header: 0x7E0)
        let defOfficial = makeDefinition(request: reqOfficial, revision: 3, source: .cloudkitPublic, origin: .officialAdmin)
        let defCommunity = makeDefinition(request: reqCommunity, revision: 7, source: .cloudkitPublic, origin: .communityApproved)

        let officialItem = makeDynamicItem(
            id: reqOfficial.formattedCode, request: reqOfficial, category: .engine,
            displayName: "analysis.dynamic.boost_target", unit: "kPa", sampleCount: 42,
            min: 95.0, median: 112.44, p95: 145.67, max: 160.2, latest: 120.0,
            medianGap: 0.25, originKind: .officialAdmin, revision: 3
        )
        let communityItem = makeDynamicItem(
            id: reqCommunity.formattedCode, request: reqCommunity, category: .engine,
            displayName: "analysis.dynamic.warm_count", unit: "  ", sampleCount: 15,
            min: 1.0, median: 2.0, p95: 4.0, max: 5.0, latest: 3.0,
            medianGap: 12.34, originKind: .communityApproved, revision: 7
        )
        let minuteGapItem = makeDynamicItem(
            id: reqMinuteGap.formattedCode, request: reqMinuteGap, category: .engine,
            displayName: "analysis.dynamic.minute_sample", unit: "°C", sampleCount: 6,
            min: 20.0, median: 25.0, p95: 30.0, max: 32.0, latest: 28.0,
            medianGap: 90.0, originKind: .officialAdmin, revision: nil
        )

        let summary = CategoryDynamicMetricSummary(
            category: .engine, items: [officialItem, communityItem, minuteGapItem],
            excludedExperimentalOrLocalCount: 1, excludedUnclassifiedCount: 0
        )
        let pres = AnalysisDynamicCategoryPresentation.build(
            from: summary,
            definitions: [reqOfficial: defOfficial, reqCommunity: defCommunity]
        )

        XCTAssertTrue(pres.isVisible)
        XCTAssertEqual(pres.tiles.count, 3)

        let tile0 = pres.tiles[0]
        XCTAssertEqual(tile0.hexCode, "7E0 / 22 110A")
        XCTAssertEqual(tile0.sampleCountText, "n = 42")
        XCTAssertEqual(tile0.minText, "95.0 kPa")
        XCTAssertEqual(tile0.medianText, "112.4 kPa")
        XCTAssertEqual(tile0.p95Text, "145.7 kPa")
        XCTAssertEqual(tile0.maxText, "160.2 kPa")
        XCTAssertEqual(tile0.latestText, "120.0 kPa")
        XCTAssertEqual(tile0.medianGapText, "0.25 s")
        XCTAssertEqual(tile0.originKindKey, "analysis.inspector.origin.official_admin")
        XCTAssertEqual(tile0.revisionLabel, "rev.3")
        XCTAssertEqual(tile0.inspector.pidItems.first?.revisionText, "rev.3")
        XCTAssertEqual(tile0.inspector.pidItems.first?.originKindKey, "analysis.inspector.origin.official_admin")
        XCTAssertEqual(tile0.inspector.pidItems.first?.masterSourceKey, "analysis.inspector.source.cloudkit_public")

        let tile1 = pres.tiles[1]
        XCTAssertEqual(tile1.minText, "1.0")
        XCTAssertEqual(tile1.medianGapText, "12.3 s")
        XCTAssertEqual(tile1.originKindKey, "analysis.inspector.origin.community_approved")
        XCTAssertEqual(tile1.revisionLabel, "rev.7")

        let tile2 = pres.tiles[2]
        XCTAssertEqual(tile2.medianGapText, "1 m 30 s")
        XCTAssertNil(tile2.revisionLabel)

        let validationTexts = pres.tiles.flatMap { $0.inspector.collectValidationTexts() }
        AnalysisPresentationTestFixtures.assertAllSafe(validationTexts)
    }

    /// 欠測・非有限値・負のギャップ／負のサンプル数が安全に `"--"` と `0` へ整形されることを検証します。
    ///
    /// 責務: `NaN`/`infinity`/`nil`/負値入力に対する表示崩れ防止と `"--"` フォールバックを確認します。
    func testNonFiniteAndMissingValuesFormatToDash() {
        let req = OBDPIDRequest(service: 0x22, pid: 0x1999, header: 0x7E0)
        let item = makeDynamicItem(
            id: req.formattedCode, request: req, category: .thermalManagement,
            displayName: "analysis.dynamic.missing_stats", unit: "°C", sampleCount: -5,
            min: .nan, median: .infinity, p95: -.infinity, max: .nan, latest: nil,
            medianGap: -1.0, originKind: .officialAdmin, revision: nil
        )
        let summary = CategoryDynamicMetricSummary(
            category: .thermalManagement, items: [item],
            excludedExperimentalOrLocalCount: 0, excludedUnclassifiedCount: 0
        )

        let pres = AnalysisDynamicCategoryPresentation.build(from: summary)
        XCTAssertTrue(pres.isVisible)
        let tile = pres.tiles[0]
        XCTAssertEqual(tile.sampleCount, 0)
        XCTAssertEqual(tile.sampleCountText, "n = 0")
        XCTAssertEqual(tile.minText, "--")
        XCTAssertEqual(tile.medianText, "--")
        XCTAssertEqual(tile.p95Text, "--")
        XCTAssertEqual(tile.maxText, "--")
        XCTAssertEqual(tile.latestText, "--")
        XCTAssertEqual(tile.medianGapText, "--")
        XCTAssertNil(tile.revisionLabel)
    }

    private func makeDynamicItem(
        id: String,
        request: OBDPIDRequest,
        category: OBDPIDCategory,
        displayName: String = "analysis.dynamic.test",
        unit: String = "kPa",
        sampleCount: Int = 10,
        min: Double = 10.0,
        median: Double = 20.0,
        p95: Double = 30.0,
        max: Double = 40.0,
        latest: Double? = 25.0,
        medianGap: TimeInterval? = 0.5,
        originKind: OBDPIDOriginKind = .officialAdmin,
        revision: Int? = 1
    ) -> CategoryDynamicMetricItem {
        let evidence = CalculationEvidenceDescriptor(
            title: displayName,
            usedPIDs: [.init(request: request, label: displayName)],
            extractionConditions: ["有効サンプル抽出"],
            formulaExpression: "value = raw",
            sampleCount: Swift.max(0, sampleCount),
            limitations: ["実測値の範囲のみを要約しています。"]
        )
        return CategoryDynamicMetricItem(
            id: id, request: request, canonicalMetricKey: nil, category: category,
            displayName: displayName, unit: unit, sampleCount: sampleCount,
            minValue: min, medianValue: median, p95Value: p95, maxValue: max,
            latestValue: latest, medianGapSeconds: medianGap,
            definitionRevision: revision, originKind: originKind, evidence: evidence
        )
    }

    private func makeDefinition(
        request: OBDPIDRequest,
        revision: Int,
        source: OBDPIDMasterSource,
        origin: OBDPIDOriginKind
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: request.service, pid: request.pid, header: request.header,
            vehicleModelCode: request.header == nil ? nil : "ZD8",
            nameKey: "obd.pid.test.name", requiredByteCount: 2, formula: "A",
            unit: "kPa", minimumValue: 0, maximumValue: 500,
            verificationStatus: .verified, masterSource: source,
            sourceURI: "t://dynamic", revision: revision, originKind: origin
        )
    }
}
