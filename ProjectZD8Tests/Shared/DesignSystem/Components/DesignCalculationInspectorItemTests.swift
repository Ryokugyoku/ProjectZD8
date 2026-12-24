import Foundation
import XCTest
@testable import ProjectZD8

/// `DesignCalculationInspectorItem` およびネスト項目の初期化規約・識別子フォールバック・同値性を検証します。
final class DesignCalculationInspectorItemTests: XCTestCase {
    /// `PIDEntry` の識別子自動生成・明示指定・同値比較を検証します。
    ///
    /// 責務: `id` 省略時は `"hexCode-labelKey"` となり、明示時はその値が維持されることを確かめます。
    func testPIDEntryIdentifierFallbackExplicitIDAndEquality() {
        let implicit = DesignCalculationInspectorItem.PIDEntry(
            hexCode: "01/5C",
            labelKey: "obd.pid.01.5C.name"
        )
        let explicit = DesignCalculationInspectorItem.PIDEntry(
            id: "custom-pid-id",
            hexCode: "01/5C",
            labelKey: "obd.pid.01.5C.name"
        )
        let duplicateImplicit = DesignCalculationInspectorItem.PIDEntry(
            hexCode: "01/5C",
            labelKey: "obd.pid.01.5C.name"
        )

        XCTAssertEqual(implicit.id, "01/5C-obd.pid.01.5C.name")
        XCTAssertEqual(implicit.hexCode, "01/5C")
        XCTAssertEqual(implicit.labelKey, "obd.pid.01.5C.name")
        XCTAssertNil(implicit.revisionText)
        XCTAssertNil(implicit.sourceKey)
        XCTAssertEqual(explicit.id, "custom-pid-id")
        XCTAssertEqual(implicit, duplicateImplicit)
        XCTAssertNotEqual(implicit, explicit)

        let withMetadata = DesignCalculationInspectorItem.PIDEntry(
            hexCode: "7A3 / 22 10D2",
            labelKey: "obd.pid.22.10D2.name",
            revisionText: "rev.4",
            sourceKey: "analysis.inspector.source.cloudkit_public"
        )
        let diffSource = DesignCalculationInspectorItem.PIDEntry(
            hexCode: "7A3 / 22 10D2",
            labelKey: "obd.pid.22.10D2.name",
            revisionText: "rev.4",
            sourceKey: "analysis.inspector.source.bundled"
        )
        XCTAssertEqual(withMetadata.revisionText, "rev.4")
        XCTAssertEqual(withMetadata.sourceKey, "analysis.inspector.source.cloudkit_public")
        XCTAssertNotEqual(withMetadata, diffSource)
    }

    /// `ThresholdEntry` の識別子自動生成・明示指定・同値比較を検証します。
    ///
    /// 責務: `id` 省略時は `label` が採用され、明示時はその値が維持されることを確かめます。
    func testThresholdEntryIdentifierFallbackExplicitIDAndEquality() {
        let implicit = DesignCalculationInspectorItem.ThresholdEntry(
            label: "注意上限",
            valueText: "120.0 °C"
        )
        let explicit = DesignCalculationInspectorItem.ThresholdEntry(
            id: "0:注意上限",
            label: "注意上限",
            valueText: "120.0 °C"
        )
        let differentValue = DesignCalculationInspectorItem.ThresholdEntry(
            label: "注意上限",
            valueText: "125.0 °C"
        )

        XCTAssertEqual(implicit.id, "注意上限")
        XCTAssertEqual(implicit.label, "注意上限")
        XCTAssertEqual(implicit.valueText, "120.0 °C")
        XCTAssertEqual(explicit.id, "0:注意上限")
        XCTAssertNotEqual(implicit, explicit)
        XCTAssertNotEqual(implicit, differentValue)
    }

    /// `DesignCalculationInspectorItem` の既定値初期化および全項目保持・同値比較を検証します。
    ///
    /// 責務: 省略可能パラメータの空既定値と、全プロパティ指定時の忠実な保持を確かめます。
    func testItemDefaultsEmptyFieldsAndPreservesExplicitValues() {
        let minimal = DesignCalculationInspectorItem(
            id: "minimal-inspector",
            titleKey: "analysis.minimal.title"
        )
        XCTAssertEqual(minimal.id, "minimal-inspector")
        XCTAssertEqual(minimal.titleKey, "analysis.minimal.title")
        XCTAssertTrue(minimal.pidItems.isEmpty)
        XCTAssertTrue(minimal.weatherMetricKeys.isEmpty)
        XCTAssertTrue(minimal.extractionConditions.isEmpty)
        XCTAssertEqual(minimal.formulaExpression, "")
        XCTAssertTrue(minimal.referenceThresholds.isEmpty)
        XCTAssertEqual(minimal.sampleCountText, "")
        XCTAssertTrue(minimal.limitations.isEmpty)

        let pids = [DesignCalculationInspectorItem.PIDEntry(id: "0:01/0C", hexCode: "01/0C", labelKey: "rpm")]
        let thresholds = [DesignCalculationInspectorItem.ThresholdEntry(id: "0:max", label: "max", valueText: "7,500 rpm")]
        let fullA = DesignCalculationInspectorItem(
            id: "full-inspector",
            titleKey: "analysis.full.title",
            pidItems: pids,
            weatherMetricKeys: ["weather.temp"],
            extractionConditions: ["水温 70°C 以上"],
            formulaExpression: "score = rpm / 100",
            referenceThresholds: thresholds,
            sampleCountText: "n = 42",
            limitations: ["定常走行のみ"]
        )
        let fullB = DesignCalculationInspectorItem(
            id: "full-inspector",
            titleKey: "analysis.full.title",
            pidItems: pids,
            weatherMetricKeys: ["weather.temp"],
            extractionConditions: ["水温 70°C 以上"],
            formulaExpression: "score = rpm / 100",
            referenceThresholds: thresholds,
            sampleCountText: "n = 42",
            limitations: ["定常走行のみ"]
        )

        XCTAssertEqual(fullA, fullB)
        XCTAssertNotEqual(minimal, fullA)
        XCTAssertEqual(fullA.pidItems, pids)
        XCTAssertEqual(fullA.weatherMetricKeys, ["weather.temp"])
        XCTAssertEqual(fullA.extractionConditions, ["水温 70°C 以上"])
        XCTAssertEqual(fullA.formulaExpression, "score = rpm / 100")
        XCTAssertEqual(fullA.referenceThresholds, thresholds)
        XCTAssertEqual(fullA.sampleCountText, "n = 42")
        XCTAssertEqual(fullA.limitations, ["定常走行のみ"])
    }
}
