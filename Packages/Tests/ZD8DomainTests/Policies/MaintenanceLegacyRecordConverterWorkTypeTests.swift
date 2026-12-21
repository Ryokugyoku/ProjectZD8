import Foundation
import XCTest
@testable import ZD8Domain
import ZD8DomainTestSupport

/// 旧形式の作業から新しい作業の型への変換規則を検証します。
final class MaintenanceLegacyRecordConverterWorkTypeTests: XCTestCase {
    /// 部品がエンジン本体の交換は、旧の記録区分によらずユニット載せ替えになります。
    ///
    /// 責務: `replacement` の第1分岐(engineAssembly)を light/heavy の両方で確認します。
    func testReplacementOfEngineAssemblyIsUnitSwap() throws {
        for kind in ["light", "heavy"] {
            let item = try MaintenanceLegacyJSONFixtures.convertedItem(kind: kind, component: "engineAssembly", operation: "replacement")
            XCTAssertEqual(item.workType, .unitSwap, "kind: \(kind)")
        }
    }

    /// 部品がトランスミッション本体の交換は、旧の記録区分によらずユニット載せ替えになります。
    ///
    /// 責務: `replacement` の第1分岐(transmission)を light/heavy の両方で確認します。
    func testReplacementOfTransmissionIsUnitSwap() throws {
        for kind in ["light", "heavy"] {
            let item = try MaintenanceLegacyJSONFixtures.convertedItem(kind: kind, component: "transmission", operation: "replacement")
            XCTAssertEqual(item.workType, .unitSwap, "kind: \(kind)")
        }
    }

    /// ユニット以外の交換は、旧が軽整備なら定期交換になります。
    ///
    /// 責務: `replacement` の第2分岐を確認します。
    func testReplacementOfOtherPartInLightRecordIsPeriodicReplacement() throws {
        let item = try MaintenanceLegacyJSONFixtures.convertedItem(kind: "light", component: "engineOil", operation: "replacement")
        XCTAssertEqual(item.workType, .periodicReplacement)
    }

    /// ユニット以外の交換は、旧が重整備なら部品交換・修理になります。
    ///
    /// 責務: `replacement` の第3分岐を確認します。
    func testReplacementOfOtherPartInHeavyRecordIsPartReplacement() throws {
        let item = try MaintenanceLegacyJSONFixtures.convertedItem(kind: "heavy", component: "brakePads", operation: "replacement")
        XCTAssertEqual(item.workType, .partReplacement)
    }

    /// 交換以外の7種の作業は、記録区分や部品に関わらず表どおりの型になります。
    ///
    /// 責務: inspection/adjustment/cleaning/diagnosis/repair/overhaul/fabrication の対応を確認します。
    func testNonReplacementOperationsMapRegardlessOfKindAndComponent() throws {
        let expectations: [(operation: String, workType: MaintenanceWorkType)] = [
            ("inspection", .inspection),
            ("adjustment", .inspection),
            ("cleaning", .inspection),
            ("diagnosis", .troubleshooting),
            ("repair", .partReplacement),
            ("overhaul", .overhaul),
            ("fabrication", .installation)
        ]
        for expectation in expectations {
            for (kind, component) in [("light", "engineOil"), ("heavy", "engineAssembly"), ("heavy", "transmission")] {
                let item = try MaintenanceLegacyJSONFixtures.convertedItem(
                    kind: kind,
                    component: component,
                    operation: expectation.operation
                )
                XCTAssertEqual(item.workType, expectation.workType, "\(expectation.operation) / \(kind) / \(component)")
            }
        }
    }

    /// 旧の作業の raw value が `legacyOperation` に選択値として残ることを確認します。
    ///
    /// 責務: 8種すべての作業が元の raw value で保存されることを確認します。
    func testLegacyOperationRawValueIsKeptAsChoice() throws {
        let operations = ["inspection", "replacement", "repair", "adjustment", "overhaul", "cleaning", "diagnosis", "fabrication"]
        for operation in operations {
            let item = try MaintenanceLegacyJSONFixtures.convertedItem(kind: "light", component: "tires", operation: operation)
            XCTAssertEqual(item.fieldValues[.legacyOperation], .choice(operation), "operation: \(operation)")
        }
    }
}
