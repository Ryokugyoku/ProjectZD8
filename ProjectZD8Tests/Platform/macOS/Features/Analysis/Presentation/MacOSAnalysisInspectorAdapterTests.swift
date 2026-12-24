#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `MacOSAnalysisInspectorAdapter` のプレゼンテーション変換精度と境界条件を検証します。
final class MacOSAnalysisInspectorAdapterTests: XCTestCase {
    /// 全フィールドが揃ったプレゼンテーションを指定 ID 付きで漏れなく写像できることを検証します。
    ///
    /// 責務: PID・気象項目・抽出条件・算出式・参考しきい値・サンプル数・限界事項および識別子の変換を確かめます。
    func testMakeItemMapsAllFieldsAndAssignsIdentifier() {
        let presentation = AnalysisCalculationInspectorPresentation(
            titleKey: "analysis.thermal.oil_heat_load.title",
            pidItems: [
                .init(id: "0:01/5C", hexCode: "01/5C", labelKey: "obd.pid.01.5C.name"),
                .init(id: "1:21/17", hexCode: "21/17", labelKey: "obd.pid.zd8.21.17.name")
            ],
            weatherMetricKeys: [
                "analysis.weather_metric.temperatureCelsius",
                "analysis.weather_metric.pressureHectopascals"
            ],
            extractionConditions: ["有効油温サンプル全件抽出", "車速 > 0 km/h"],
            formulaExpression: "HeatLoadIndex = min(100, load)",
            referenceThresholds: [
                .init(id: "0:注意帯下限", label: "注意帯下限", valueText: "115.0 °C"),
                .init(id: "1:警戒帯下限", label: "警戒帯下限", valueText: "125.0 °C")
            ],
            sampleCount: 128,
            sampleCountText: "n = 128",
            limitations: ["参考目安値です。"]
        )

        let itemA = MacOSAnalysisInspectorAdapter.makeItem(from: presentation, id: "thermal-card-1")
        let itemB = MacOSAnalysisInspectorAdapter.makeItem(from: presentation, id: "thermal-card-2")

        XCTAssertEqual(itemA.id, "thermal-card-1")
        XCTAssertEqual(itemB.id, "thermal-card-2")
        XCTAssertNotEqual(itemA, itemB)
        XCTAssertEqual(itemA.titleKey, "analysis.thermal.oil_heat_load.title")
        XCTAssertEqual(itemA.pidItems, [
            DesignCalculationInspectorItem.PIDEntry(id: "0:01/5C", hexCode: "01/5C", labelKey: "obd.pid.01.5C.name"),
            DesignCalculationInspectorItem.PIDEntry(id: "1:21/17", hexCode: "21/17", labelKey: "obd.pid.zd8.21.17.name")
        ])
        XCTAssertEqual(itemA.weatherMetricKeys, [
            "analysis.weather_metric.temperatureCelsius",
            "analysis.weather_metric.pressureHectopascals"
        ])
        XCTAssertEqual(itemA.extractionConditions, ["有効油温サンプル全件抽出", "車速 > 0 km/h"])
        XCTAssertEqual(itemA.formulaExpression, "HeatLoadIndex = min(100, load)")
        XCTAssertEqual(itemA.referenceThresholds, [
            DesignCalculationInspectorItem.ThresholdEntry(id: "0:注意帯下限", label: "注意帯下限", valueText: "115.0 °C"),
            DesignCalculationInspectorItem.ThresholdEntry(id: "1:警戒帯下限", label: "警戒帯下限", valueText: "125.0 °C")
        ])
        XCTAssertEqual(itemA.sampleCountText, "n = 128")
        XCTAssertEqual(itemA.limitations, ["参考目安値です。"])
    }

    /// 空配列や空文字列を含む最小プレゼンテーションを安全に写像できることを検証します。
    ///
    /// 責務: 空の PID・しきい値・配列入力でも欠損やクラッシュなく空項目へ変換されることを確かめます。
    func testMakeItemHandlesEmptyCollectionsSafely() {
        let presentation = AnalysisCalculationInspectorPresentation(
            titleKey: "analysis.empty.title",
            pidItems: [],
            weatherMetricKeys: [],
            extractionConditions: [],
            formulaExpression: "",
            referenceThresholds: [],
            sampleCount: 0,
            sampleCountText: "n = 0",
            limitations: []
        )

        let item = MacOSAnalysisInspectorAdapter.makeItem(from: presentation, id: "")

        XCTAssertEqual(item.id, "")
        XCTAssertEqual(item.titleKey, "analysis.empty.title")
        XCTAssertTrue(item.pidItems.isEmpty)
        XCTAssertTrue(item.weatherMetricKeys.isEmpty)
        XCTAssertTrue(item.extractionConditions.isEmpty)
        XCTAssertEqual(item.formulaExpression, "")
        XCTAssertTrue(item.referenceThresholds.isEmpty)
        XCTAssertEqual(item.sampleCountText, "n = 0")
        XCTAssertTrue(item.limitations.isEmpty)
    }

    /// 定義リビジョン・採用ソース・16 進 DID/CAN ヘッダーが `DesignCalculationInspectorItem.PIDEntry` へ写像されることを検証します。
    ///
    /// 責務: `revisionText`（`rev.X`）と `masterSourceKey` が欠落なく変換されることを確認します。
    func testMakeItemMapsDefinitionRevisionSourceAndExtendedHexCode() {
        let presentation = AnalysisCalculationInspectorPresentation(
            titleKey: "analysis.drivetrain.atf.title",
            pidItems: [
                .init(
                    id: "0:7A3 / 22 10D2",
                    hexCode: "7A3 / 22 10D2",
                    labelKey: "obd.pid.22.10D2.name",
                    definitionRevision: 4,
                    masterSourceKey: "analysis.inspector.source.cloudkit_public"
                )
            ],
            weatherMetricKeys: [],
            extractionConditions: [],
            formulaExpression: "A-40",
            referenceThresholds: [],
            sampleCount: 5,
            sampleCountText: "n = 5",
            limitations: []
        )

        let item = MacOSAnalysisInspectorAdapter.makeItem(from: presentation, id: "atf-macos")
        XCTAssertEqual(item.pidItems, [
            DesignCalculationInspectorItem.PIDEntry(
                id: "0:7A3 / 22 10D2",
                hexCode: "7A3 / 22 10D2",
                labelKey: "obd.pid.22.10D2.name",
                revisionText: "rev.4",
                sourceKey: "analysis.inspector.source.cloudkit_public"
            )
        ])
    }
}
#endif
