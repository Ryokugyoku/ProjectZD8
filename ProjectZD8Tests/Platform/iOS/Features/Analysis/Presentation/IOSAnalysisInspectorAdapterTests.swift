#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `IOSAnalysisInspectorAdapter` のプレゼンテーション変換精度と境界条件を検証します。
final class IOSAnalysisInspectorAdapterTests: XCTestCase {
    /// 全フィールドが揃ったプレゼンテーションを指定 ID 付きで漏れなく写像できることを検証します。
    ///
    /// 責務: PID・気象項目・抽出条件・算出式・参考しきい値・サンプル数・限界事項および識別子の変換を確かめます。
    func testMakeItemMapsAllFieldsAndAssignsIdentifier() {
        let presentation = AnalysisCalculationInspectorPresentation(
            titleKey: "analysis.engine.ltft.title",
            pidItems: [
                .init(id: "0:01/07", hexCode: "01/07", labelKey: "obd.pid.01.07.name"),
                .init(id: "1:01/05", hexCode: "01/05", labelKey: "obd.pid.01.05.name")
            ],
            weatherMetricKeys: ["analysis.weather_metric.temperatureCelsius"],
            extractionConditions: ["定常走行域のみ抽出"],
            formulaExpression: "LTFT_adj = LTFT - k * deltaRho",
            referenceThresholds: [
                .init(id: "0:基準帯", label: "基準帯", valueText: "±5.0 %")
            ],
            sampleCount: 64,
            sampleCountText: "n = 64",
            limitations: ["高地走行時の補正推定値です。"]
        )

        let itemA = IOSAnalysisInspectorAdapter.makeItem(from: presentation, id: "engine-sheet-1")
        let itemB = IOSAnalysisInspectorAdapter.makeItem(from: presentation, id: "engine-sheet-2")

        XCTAssertEqual(itemA.id, "engine-sheet-1")
        XCTAssertEqual(itemB.id, "engine-sheet-2")
        XCTAssertNotEqual(itemA, itemB)
        XCTAssertEqual(itemA.titleKey, "analysis.engine.ltft.title")
        XCTAssertEqual(itemA.pidItems, [
            DesignCalculationInspectorItem.PIDEntry(id: "0:01/07", hexCode: "01/07", labelKey: "obd.pid.01.07.name"),
            DesignCalculationInspectorItem.PIDEntry(id: "1:01/05", hexCode: "01/05", labelKey: "obd.pid.01.05.name")
        ])
        XCTAssertEqual(itemA.weatherMetricKeys, ["analysis.weather_metric.temperatureCelsius"])
        XCTAssertEqual(itemA.extractionConditions, ["定常走行域のみ抽出"])
        XCTAssertEqual(itemA.formulaExpression, "LTFT_adj = LTFT - k * deltaRho")
        XCTAssertEqual(itemA.referenceThresholds, [
            DesignCalculationInspectorItem.ThresholdEntry(id: "0:基準帯", label: "基準帯", valueText: "±5.0 %")
        ])
        XCTAssertEqual(itemA.sampleCountText, "n = 64")
        XCTAssertEqual(itemA.limitations, ["高地走行時の補正推定値です。"])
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

        let item = IOSAnalysisInspectorAdapter.makeItem(from: presentation, id: "")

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

        let item = IOSAnalysisInspectorAdapter.makeItem(from: presentation, id: "atf-ios")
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
