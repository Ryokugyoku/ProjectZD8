import XCTest
@testable import ProjectZD8

/// 作業の型の重さ判定を検証します。
final class MaintenanceWorkTypeTests: XCTestCase {
    /// 全7種の型が定義どおりであることを確認します。
    ///
    /// 責務: 型の集合が仕様の7種と一致することを確認します。
    func testAllCasesAreTheSevenSpecifiedTypes() {
        let expected: Set<String> = [
            "periodicReplacement", "inspection", "partReplacement", "unitSwap",
            "overhaul", "installation", "troubleshooting"
        ]
        XCTAssertEqual(Set(MaintenanceWorkType.allCases.map(\.rawValue)), expected)
        XCTAssertEqual(MaintenanceWorkType.allCases.count, 7)
    }

    /// ユニット載せ替えとオーバーホールだけが重い型です。
    ///
    /// 責務: 全7種の `isHeavy` を1種ずつ確認します。
    func testIsHeavyForEveryWorkType() {
        let expectations: [(MaintenanceWorkType, Bool)] = [
            (.periodicReplacement, false),
            (.inspection, false),
            (.partReplacement, false),
            (.unitSwap, true),
            (.overhaul, true),
            (.installation, false),
            (.troubleshooting, false)
        ]
        for (workType, expected) in expectations {
            XCTAssertEqual(workType.isHeavy, expected, "\(workType)")
        }
    }
}
