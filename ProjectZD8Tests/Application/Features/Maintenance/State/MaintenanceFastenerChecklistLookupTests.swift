import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceFastenerChecklist` の本数の求め方と1本の差し替えを検証します。
final class MaintenanceFastenerChecklistLookupTests: XCTestCase {
    /// 本数の指定があれば、証跡の数に関わらずそれが本数です。
    ///
    /// 責務: `expectedCount` の優先を、0 を含めて確認します。
    func testBoltCountPrefersExpectedCount() {
        var group = MaintenanceFastenerGroup(name: "G", expectedCount: 8)
        group.installations = [FastenerInstallationEvidence(position: "#1")]
        XCTAssertEqual(MaintenanceFastenerChecklist.boltCount(of: group), 8)

        group.expectedCount = 0
        XCTAssertEqual(MaintenanceFastenerChecklist.boltCount(of: group), 0)
    }

    /// 本数の指定がなければ、証跡の数が本数です。
    ///
    /// 責務: nil の時のフォールバックを確認します。
    func testBoltCountFallsBackToInstallationCount() {
        var group = MaintenanceFastenerGroup(name: "G")
        XCTAssertEqual(MaintenanceFastenerChecklist.boltCount(of: group), 0)

        group.installations = [FastenerInstallationEvidence(position: "#1"), FastenerInstallationEvidence(position: "#2")]
        XCTAssertEqual(MaintenanceFastenerChecklist.boltCount(of: group), 2)
    }

    /// 同じ ID の1本だけが渡した内容に差し替わります。
    ///
    /// 責務: 対象の内容・順序・ほかの本の不変を確認します。
    func testReplacingSwapsOnlyMatchingEvidence() {
        var group = MaintenanceFastenerGroup(name: "G")
        group.installations = [FastenerInstallationEvidence(position: "#1"), FastenerInstallationEvidence(position: "#2")]
        var edited = group.installations[1]
        edited.torqueNewtonMeters = 42
        edited.tool = "Wrench"
        edited.notes = "ok"

        let result = MaintenanceFastenerChecklist.replacing(group, evidence: edited)

        XCTAssertEqual(result.installations[1], edited)
        XCTAssertEqual(result.installations[0], group.installations[0])
        XCTAssertEqual(result.installations.count, 2)
    }

    /// ない ID の差し替えは、何も変えません。
    ///
    /// 責務: 未知の証跡でグループが変化しないことを確認します。
    func testReplacingUnknownIDChangesNothing() {
        var group = MaintenanceFastenerGroup(name: "G")
        group.installations = [FastenerInstallationEvidence(position: "#1")]

        let result = MaintenanceFastenerChecklist.replacing(group, evidence: FastenerInstallationEvidence(position: "X"))

        XCTAssertEqual(result, group)
    }
}
