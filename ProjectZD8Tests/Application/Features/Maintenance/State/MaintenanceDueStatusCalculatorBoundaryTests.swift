import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceDueStatusCalculator` の段階判定の境界(0・10%・30日)と基準なしの扱いを検証します。
final class MaintenanceDueStatusCalculatorBoundaryTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    /// 前回: 2025-01-01、走行距離 10000 km の定期交換 1件で状態を計算します。
    private func status(
        nextDue: MaintenanceInterval?,
        current: Double?,
        now: Date = F.date(2025, 1, 1),
        lastOdometer: Double? = 10_000
    ) -> MaintenanceDueStatus? {
        let record = F.record(at: F.date(2025, 1, 1), odometer: lastOdometer, items: [F.item(F.filter, nextDue: nextDue)])
        return MaintenanceDueStatusCalculator.statuses(
            records: [record], vehicleID: F.vehicleA, catalog: F.catalog(),
            currentOdometer: current, now: now, calendar: F.calendar
        ).first
    }

    private let tenThousand = MaintenanceInterval(kilometers: 10_000, months: nil)

    /// 距離の残りが 0 なら overdue、超過でも overdue です。
    ///
    /// 責務: 距離の 0 境界を確認します。
    func testDistanceOverdueAtZeroAndBeyond() {
        XCTAssertEqual(status(nextDue: tenThousand, current: 20_000)?.level, .overdue)
        XCTAssertEqual(status(nextDue: tenThousand, current: 20_000)?.remainingKilometers, 0)
        XCTAssertEqual(status(nextDue: tenThousand, current: 20_500)?.level, .overdue)
        XCTAssertEqual(status(nextDue: tenThousand, current: 19_999)?.level, .soon)
    }

    /// 距離の残りが目安のちょうど 10% なら soon、少し超えると ok です。
    ///
    /// 責務: 距離の 10% 境界を確認します。
    func testDistanceSoonAtExactlyTenPercent() {
        XCTAssertEqual(status(nextDue: tenThousand, current: 19_000)?.level, .soon)
        XCTAssertEqual(status(nextDue: tenThousand, current: 18_999)?.level, .ok)
        XCTAssertEqual(status(nextDue: tenThousand, current: 11_000)?.level, .ok)
    }

    /// 日数の残りが 0 なら overdue、30日なら soon、31日なら ok です。
    ///
    /// 責務: 日数の 0・30日・31日の境界を確認します。
    func testDaysBoundaries() {
        let oneMonth = MaintenanceInterval(kilometers: nil, months: 1)

        XCTAssertEqual(status(nextDue: oneMonth, current: nil, now: F.date(2025, 2, 1))?.level, .overdue)
        XCTAssertEqual(status(nextDue: oneMonth, current: nil, now: F.date(2025, 2, 2))?.level, .overdue)
        XCTAssertEqual(status(nextDue: oneMonth, current: nil, now: F.date(2025, 1, 31))?.level, .soon)
        XCTAssertEqual(status(nextDue: oneMonth, current: nil, now: F.date(2025, 1, 2))?.remainingDays, 30)
        XCTAssertEqual(status(nextDue: oneMonth, current: nil, now: F.date(2025, 1, 2))?.level, .soon)
        XCTAssertEqual(status(nextDue: oneMonth, current: nil, now: F.date(2025, 1, 1))?.remainingDays, 31)
        XCTAssertEqual(status(nextDue: oneMonth, current: nil, now: F.date(2025, 1, 1))?.level, .ok)
    }

    /// 距離と期間の両方がある場合、どちらかが厳しければその段階になります。
    ///
    /// 責務: 距離が ok でも日数が overdue なら overdue、日数が ok でも距離が soon なら soon になることを確認します。
    func testWorstOfDistanceAndDaysDecidesLevel() {
        let both = MaintenanceInterval(kilometers: 10_000, months: 1)

        XCTAssertEqual(status(nextDue: both, current: 11_000, now: F.date(2025, 2, 1))?.level, .overdue)
        XCTAssertEqual(status(nextDue: both, current: 19_000, now: F.date(2025, 1, 1))?.level, .soon)
        XCTAssertEqual(status(nextDue: both, current: 11_000, now: F.date(2025, 1, 1))?.level, .ok)
        XCTAssertEqual(status(nextDue: both, current: 20_000, now: F.date(2025, 1, 1))?.level, .overdue)
    }

    /// 外部走行距離も整備記録走行距離も nil なら距離は使わず、期間があれば期間だけで判定します。
    ///
    /// 責務: 双方の走行距離が一切ない場合のみ距離が使われないことを確認します。
    func testNilCurrentOdometerUsesOnlyDays() {
        let both = MaintenanceInterval(kilometers: 10_000, months: 1)

        let result = status(nextDue: both, current: nil, now: F.date(2025, 1, 1), lastOdometer: nil)

        XCTAssertNil(result?.remainingKilometers)
        XCTAssertEqual(result?.remainingDays, 31)
        XCTAssertEqual(result?.level, .ok)
    }

    /// 外部走行距離も整備記録走行距離も nil で期間もなければ対象外です。
    ///
    /// 責務: 使える基準がない部品が除かれることを確認します。
    func testNilCurrentOdometerWithoutPeriodIsExcluded() {
        XCTAssertNil(status(nextDue: tenThousand, current: nil, lastOdometer: nil))
    }

    /// 前回の走行距離が nil なら距離は使わず、期間があれば期間だけで判定します。
    ///
    /// 責務: 前回の走行距離なしの扱いを確認します。
    func testNilLastOdometerUsesOnlyDays() {
        let both = MaintenanceInterval(kilometers: 10_000, months: 1)

        let result = status(nextDue: both, current: 99_000, now: F.date(2025, 1, 1), lastOdometer: nil)

        XCTAssertNil(result?.dueOdometerKilometers)
        XCTAssertNil(result?.remainingKilometers)
        XCTAssertNil(result?.lastOdometerKilometers)
        XCTAssertEqual(result?.level, .ok)
    }

    /// 前回の走行距離が nil で期間もなければ対象外です。
    ///
    /// 責務: 距離だけの目安で前回の距離がない部品が除かれることを確認します。
    func testNilLastOdometerWithoutPeriodIsExcluded() {
        XCTAssertNil(status(nextDue: tenThousand, current: 99_000, lastOdometer: nil))
    }
}
