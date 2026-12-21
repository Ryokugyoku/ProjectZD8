import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceIntervalEditing` が距離と月数の入力から次回目安を作る規則を検証します。
final class MaintenanceIntervalEditingTests: XCTestCase {
    /// 距離も月数もなければ目安なしです。
    ///
    /// 責務: 両方 nil で nil を返すことを確認します。
    func testBothNilReturnsNil() {
        XCTAssertNil(MaintenanceIntervalEditing.interval(kilometers: nil, months: nil))
    }

    /// 距離だけがあれば、月数なしの目安です。
    ///
    /// 責務: 片方だけの入力がもう片方を nil のまま保つことを確認します。
    func testKilometersOnly() {
        XCTAssertEqual(
            MaintenanceIntervalEditing.interval(kilometers: 5_000, months: nil),
            MaintenanceInterval(kilometers: 5_000, months: nil)
        )
    }

    /// 月数だけがあれば、距離なしの目安です。
    ///
    /// 責務: 月数のみの入力を確認します。
    func testMonthsOnly() {
        XCTAssertEqual(
            MaintenanceIntervalEditing.interval(kilometers: nil, months: 6),
            MaintenanceInterval(kilometers: nil, months: 6)
        )
    }

    /// 両方あれば両方を持つ目安です。
    ///
    /// 責務: 両方の入力が保たれることを確認します。
    func testBothPresent() {
        XCTAssertEqual(
            MaintenanceIntervalEditing.interval(kilometers: 10_000, months: 12),
            MaintenanceInterval(kilometers: 10_000, months: 12)
        )
    }
}
