import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceFastenerChecklist.status(of:)` の各フラグと境界を検証します。
final class MaintenanceFastenerStatusTests: XCTestCase {
    /// 本数・回収本数・チェック済みの数を指定して、締結グループを作ります。
    private func makeGroup(expected: Int?, removed: Int, total: Int, checked: Int = 0) -> MaintenanceFastenerGroup {
        let installations = (0..<total).map { index in
            FastenerInstallationEvidence(
                position: "#\(index + 1)",
                tightenedAt: index < checked ? Date(timeIntervalSinceReferenceDate: 1) : nil
            )
        }
        return MaintenanceFastenerGroup(name: "G", expectedCount: expected, removedCount: removed, installations: installations)
    }

    /// `total` は証跡の数、`checked` は締め付け日時がある数です。
    ///
    /// 責務: 数え方が証跡の並びから決まることを確認します。
    func testTotalAndChecked() {
        let status = MaintenanceFastenerChecklist.status(of: makeGroup(expected: 5, removed: 5, total: 5, checked: 2))

        XCTAssertEqual(status.total, 5)
        XCTAssertEqual(status.checked, 2)
    }

    /// `expectedCount` が nil なら、回収不足にはなりません。
    ///
    /// 責務: 想定本数なしでは回収本数が何でも警告しないことを確認します。
    func testRemovalShortageIsFalseWithoutExpected() {
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: nil, removed: 0, total: 0)).removalShortage)
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: nil, removed: 3, total: 3)).removalShortage)
    }

    /// 回収本数が想定より少ない時だけ、回収不足です。
    ///
    /// 責務: 少ない・等しい・多いの境界を確認します。
    func testRemovalShortageBoundary() {
        XCTAssertTrue(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 10, removed: 9, total: 10)).removalShortage)
        XCTAssertTrue(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 10, removed: 0, total: 10)).removalShortage)
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 10, removed: 10, total: 10)).removalShortage)
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 10, removed: 11, total: 10)).removalShortage)
    }

    /// 回収本数が 0 の時は、本数の不一致にはなりません。
    ///
    /// 責務: `removedCount == 0` が証跡の数と違っても警告しないことを確認します。
    func testCountMismatchIsFalseWhenNothingRemoved() {
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 4, removed: 0, total: 4)).countMismatch)
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: nil, removed: 0, total: 0)).countMismatch)
    }

    /// 回収本数があり、証跡の数と違う時だけ、本数の不一致です。
    ///
    /// 責務: 等しい・少ない・多いの境界を確認します。
    func testCountMismatchBoundary() {
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 4, removed: 4, total: 4)).countMismatch)
        XCTAssertTrue(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 4, removed: 3, total: 4)).countMismatch)
        XCTAssertTrue(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 4, removed: 5, total: 4)).countMismatch)
        XCTAssertTrue(MaintenanceFastenerChecklist.status(of: makeGroup(expected: nil, removed: 1, total: 0)).countMismatch)
    }

    /// 証跡が 0 本なら、完了ではありません。
    ///
    /// 責務: `total == 0` で `isComplete` が false になることを確認します。
    func testIsCompleteFalseWhenNoEvidence() {
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 0, removed: 0, total: 0)).isComplete)
    }

    /// 一部だけチェックした状態は完了ではなく、全部チェックすると完了です。
    ///
    /// 責務: `checked == total` の境界を確認します。
    func testIsCompleteBoundary() {
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 3, removed: 3, total: 3, checked: 0)).isComplete)
        XCTAssertFalse(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 3, removed: 3, total: 3, checked: 2)).isComplete)
        XCTAssertTrue(MaintenanceFastenerChecklist.status(of: makeGroup(expected: 3, removed: 3, total: 3, checked: 3)).isComplete)
    }
}
