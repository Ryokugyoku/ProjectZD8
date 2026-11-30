import XCTest
@testable import ProjectZD8

/// `MaintenanceDueRemainingDescription` が残り距離・残り日数の文言キーと絶対値を決める規則を検証します。
final class MaintenanceDueRemainingDescriptionTests: XCTestCase {
    private func status(kilometers: Double?, days: Int?) -> MaintenanceDueStatus {
        MaintenanceDueStatus(
            partID: MaintenanceTestFixtures.oil,
            lastPerformedAt: MaintenanceTestFixtures.date(2025, 1, 1),
            lastOdometerKilometers: nil,
            dueDate: nil,
            dueOdometerKilometers: nil,
            remainingKilometers: kilometers,
            remainingDays: days,
            level: .ok
        )
    }

    /// 残り距離が正なら「あと」のキーと値そのものです。
    func testDistanceRemaining() {
        let text = MaintenanceDueRemainingDescription.distance(for: status(kilometers: 1_500, days: nil))

        XCTAssertEqual(text?.localizationKey, "maintenance.due.remaining_distance")
        XCTAssertEqual(text?.kilometers, 1_500)
        XCTAssertNil(text?.days)
    }

    /// 残り距離が0なら超過のキーで、値は0です。
    func testDistanceZeroIsOverdue() {
        let text = MaintenanceDueRemainingDescription.distance(for: status(kilometers: 0, days: nil))

        XCTAssertEqual(text?.localizationKey, "maintenance.due.overdue_distance")
        XCTAssertEqual(text?.kilometers, 0)
    }

    /// 残り距離が負なら超過のキーで、値は絶対値です。
    func testDistanceNegativeIsOverdueWithAbsoluteValue() {
        let text = MaintenanceDueRemainingDescription.distance(for: status(kilometers: -250.5, days: nil))

        XCTAssertEqual(text?.localizationKey, "maintenance.due.overdue_distance")
        XCTAssertEqual(text?.kilometers, 250.5)
    }

    /// 残り距離が nil なら nil です。日数があっても影響しません。
    func testDistanceNilReturnsNil() {
        XCTAssertNil(MaintenanceDueRemainingDescription.distance(for: status(kilometers: nil, days: 10)))
    }

    /// 残り日数が正なら「あと」のキーと値そのものです。
    func testDaysRemaining() {
        let text = MaintenanceDueRemainingDescription.days(for: status(kilometers: nil, days: 30))

        XCTAssertEqual(text?.localizationKey, "maintenance.due.remaining_days")
        XCTAssertEqual(text?.days, 30)
        XCTAssertNil(text?.kilometers)
    }

    /// 残り日数が0なら超過のキーで、値は0です。
    func testDaysZeroIsOverdue() {
        let text = MaintenanceDueRemainingDescription.days(for: status(kilometers: nil, days: 0))

        XCTAssertEqual(text?.localizationKey, "maintenance.due.overdue_days")
        XCTAssertEqual(text?.days, 0)
    }

    /// 残り日数が負なら超過のキーで、値は絶対値です。
    func testDaysNegativeIsOverdueWithAbsoluteValue() {
        let text = MaintenanceDueRemainingDescription.days(for: status(kilometers: nil, days: -7))

        XCTAssertEqual(text?.localizationKey, "maintenance.due.overdue_days")
        XCTAssertEqual(text?.days, 7)
    }

    /// 残り日数が nil なら nil です。距離があっても影響しません。
    func testDaysNilReturnsNil() {
        XCTAssertNil(MaintenanceDueRemainingDescription.days(for: status(kilometers: 100, days: nil)))
    }
}
