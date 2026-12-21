import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceDueStatusCalculator` の対象選定・目安の優先・並び順を検証します。
final class MaintenanceDueStatusCalculatorTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private let now = F.date(2025, 1, 15)

    private func statuses(_ records: [MaintenanceRecord], current: Double? = nil, now: Date? = nil) -> [MaintenanceDueStatus] {
        MaintenanceDueStatusCalculator.statuses(
            records: records, vehicleID: F.vehicleA, catalog: F.catalog(),
            currentOdometer: current, now: now ?? self.now, calendar: F.calendar
        )
    }

    private func completed(_ item: MaintenanceWorkItem, at date: Date = F.date(2025, 1, 1), odometer: Double? = 10_000) -> MaintenanceRecord {
        F.record(at: date, odometer: odometer, items: [item])
    }

    /// 対象は定期交換・部品交換・ユニット載せ替えだけです。
    ///
    /// 責務: 他の作業の型の明細が目安の対象外であることを確認します。
    func testOnlyReplacementWorkTypesAreTargets() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: 6)
        let excluded: [MaintenanceWorkType] = [.inspection, .overhaul, .installation, .troubleshooting]
        let excludedRecords = excluded.map { completed(F.item(F.oil, $0, nextDue: interval)) }
        XCTAssertTrue(statuses(excludedRecords).isEmpty)

        let included: [(MaintenanceCatalogPartID, MaintenanceWorkType)] = [
            (F.oil, .periodicReplacement), (F.pads, .partReplacement), (F.tires, .unitSwap)
        ]
        let includedRecords = included.map { completed(F.item($0.0, $0.1, nextDue: interval)) }
        XCTAssertEqual(Set(statuses(includedRecords).map(\.partID)), [F.oil, F.pads, F.tires])
    }

    /// 作業中・削除済み・他の車両の記録は使いません。
    ///
    /// 責務: 3種類の除外を確認します。
    func testExcludesInProgressDeletedAndOtherVehicleRecords() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: 6)
        let items = [F.item(F.oil, nextDue: interval)]
        let records = [
            F.record(at: F.date(2025, 1, 1), odometer: 1, status: .inProgress, items: items),
            F.record(at: F.date(2025, 1, 1), odometer: 1, deleted: true, items: items),
            F.record(vehicle: F.vehicleB, at: F.date(2025, 1, 1), odometer: 1, items: items)
        ]

        XCTAssertTrue(statuses(records).isEmpty)
    }

    /// 部品ごとに一番新しい対象の明細を使います。
    ///
    /// 責務: 新しい記録が古い記録より優先され、同じ部品は1件にまとまることを確認します。
    func testUsesNewestTargetItemPerPart() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: nil)
        let records = [
            completed(F.item(F.oil, nextDue: interval), at: F.date(2024, 6, 1), odometer: 5_000),
            completed(F.item(F.oil, nextDue: interval), at: F.date(2025, 1, 1), odometer: 12_000),
            completed(F.item(F.pads, nextDue: interval), at: F.date(2024, 12, 1), odometer: 8_000)
        ]

        let result = statuses(records, current: 13_000)

        XCTAssertEqual(result.count, 2)
        let oil = result.first { $0.partID == F.oil }
        XCTAssertEqual(oil?.lastOdometerKilometers, 12_000)
        XCTAssertEqual(oil?.dueOdometerKilometers, 22_000)
    }

    /// 新しい記録が対象外(作業中・点検)なら、その前の対象の明細を使います。
    ///
    /// 責務: 除外された新しい記録が古い対象を隠さないことを確認します。
    func testSkipsNewerNonTargetItemsAndFallsBackToOlderTarget() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: nil)
        let records = [
            completed(F.item(F.oil, nextDue: interval), at: F.date(2024, 6, 1), odometer: 5_000),
            F.record(at: F.date(2025, 1, 1), odometer: 12_000, status: .inProgress, items: [F.item(F.oil, nextDue: interval)]),
            completed(F.item(F.oil, .inspection, nextDue: interval), at: F.date(2025, 1, 5), odometer: 13_000)
        ]

        let result = statuses(records, current: 6_000)

        XCTAssertEqual(result.map(\.lastOdometerKilometers), [5_000])
    }

    /// 明細の `nextDue` はカタログの既定より優先し、混ぜません。
    ///
    /// 責務: 明細の値(距離のみ)の場合に既定の月数が使われないことを確認します。
    func testItemNextDueOverridesCatalogDefaultCompletely() {
        let own = MaintenanceInterval(kilometers: 5_000, months: nil)

        let result = statuses([completed(F.item(F.oil, nextDue: own))], current: 11_000)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].dueOdometerKilometers, 15_000)
        XCTAssertNil(result[0].dueDate)
        XCTAssertNil(result[0].remainingDays)
    }

    /// 明細に目安がなければカタログの既定を使います。
    ///
    /// 責務: 既定(10000 km / 12か月)から期限が出ることを確認します。
    func testCatalogDefaultIsUsedWhenItemHasNoNextDue() {
        let result = statuses([completed(F.item(F.oil))], current: 11_000)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].dueOdometerKilometers, 20_000)
        XCTAssertEqual(result[0].dueDate, F.date(2026, 1, 1))
        XCTAssertEqual(result[0].remainingKilometers, 9_000)
        XCTAssertEqual(result[0].remainingDays, 351)
        XCTAssertEqual(result[0].level, .ok)
    }

    /// 目安がどこにもない部品と、部品なしの明細は対象外です。
    ///
    /// 責務: 明細にもカタログにも目安がない場合と、部品なしの場合を確認します。
    func testNoIntervalOrNoPartIsExcluded() {
        let records = [
            completed(F.item(F.filter)),
            completed(F.item(nil, .partReplacement, nextDue: MaintenanceInterval(kilometers: 1_000, months: 1)))
        ]

        XCTAssertTrue(statuses(records, current: 50_000).isEmpty)
    }

    /// 結果の各項目が前回の記録と目安から決まります。
    ///
    /// 責務: 期限・残り・前回の値を確認します(距離と期間の両方)。
    func testStatusValuesForDistanceAndPeriod() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: 3)

        let result = statuses([completed(F.item(F.oil, nextDue: interval))], current: 15_000)

        XCTAssertEqual(result.count, 1)
        let status = result[0]
        XCTAssertEqual(status.partID, F.oil)
        XCTAssertEqual(status.lastPerformedAt, F.date(2025, 1, 1))
        XCTAssertEqual(status.lastOdometerKilometers, 10_000)
        XCTAssertEqual(status.dueOdometerKilometers, 20_000)
        XCTAssertEqual(status.remainingKilometers, 5_000)
        XCTAssertEqual(status.dueDate, F.date(2025, 4, 1))
        XCTAssertEqual(status.remainingDays, 76)
        XCTAssertEqual(status.level, .ok)
    }

    /// 並びは overdue → soon → ok、同じ段階では残り日数の少ない順、日数なしは最後です。
    ///
    /// 責務: 並び順の全規則を1つの入力で確認します。
    func testSortOrder() {
        let records = [
            completed(F.item(F.oil, nextDue: MaintenanceInterval(months: 3)), at: F.date(2025, 1, 1)),
            completed(F.item(F.filter, nextDue: MaintenanceInterval(months: 2)), at: F.date(2025, 1, 1)),
            completed(F.item(F.plug, nextDue: MaintenanceInterval(months: 1)), at: F.date(2025, 1, 1)),
            completed(F.item(F.tires, nextDue: MaintenanceInterval(months: 1)), at: F.date(2024, 10, 1)),
            completed(F.item(F.pads, nextDue: MaintenanceInterval(kilometers: 100_000)), at: F.date(2025, 1, 1))
        ]

        let result = statuses(records, current: 10_000)

        XCTAssertEqual(result.map(\.partID), [F.tires, F.plug, F.filter, F.oil, F.pads])
        XCTAssertEqual(result.map(\.level), [.overdue, .soon, .ok, .ok, .ok])
    }

    /// 同じ段階では残り日数が少ない(より超過している)順です。
    ///
    /// 責務: overdue 同士の並びを確認します。
    func testOverdueItemsAreOrderedByRemainingDays() {
        let records = [
            completed(F.item(F.oil, nextDue: MaintenanceInterval(months: 1)), at: F.date(2024, 12, 1)),
            completed(F.item(F.filter, nextDue: MaintenanceInterval(months: 1)), at: F.date(2024, 10, 1))
        ]

        XCTAssertEqual(statuses(records).map(\.partID), [F.filter, F.oil])
    }

    /// OBD 走行距離が `nil` でも対象車両の完了済み・非削除記録の最大走行距離から残り距離と段階を算出することを検証します。
    ///
    /// 責務: OBD 未取得車両における整備記録走行距離参照（Issue #44 ⑤）を確認します。
    func testUsesMaxCompletedRecordOdometerWhenExternalOdometerIsNil() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: nil)
        let records = [
            completed(F.item(F.oil, nextDue: interval), at: F.date(2024, 1, 1), odometer: 5_000),
            completed(F.item(F.filter, .inspection), at: F.date(2025, 1, 10), odometer: 14_500)
        ]

        let result = statuses(records, current: nil)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].partID, F.oil)
        XCTAssertEqual(result[0].dueOdometerKilometers, 15_000)
        XCTAssertEqual(result[0].remainingKilometers, 500)
        XCTAssertEqual(result[0].level, .soon)
    }

    /// OBD 走行距離と整備記録の最大走行距離のうち大きい方が採用されることを検証します。
    ///
    /// 責務: 整備記録が新しい場合（記録 > OBD）と OBD が新しい場合（OBD > 記録）の双方を確認します。
    func testUsesLargerOfExternalOdometerAndCompletedRecordOdometer() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: nil)
        let oil = completed(F.item(F.oil, nextDue: interval), at: F.date(2024, 6, 1), odometer: 10_000)
        let newerInspection = completed(F.item(F.filter, .inspection), at: F.date(2025, 1, 10), odometer: 21_000)

        let recordWins = statuses([oil, newerInspection], current: 15_000)
        XCTAssertEqual(recordWins.first?.remainingKilometers, -1_000)
        XCTAssertEqual(recordWins.first?.level, .overdue)

        let obdWins = statuses([oil, newerInspection], current: 25_000)
        XCTAssertEqual(obdWins.first?.remainingKilometers, -5_000)
        XCTAssertEqual(obdWins.first?.level, .overdue)
    }

    /// 作業中・削除済み・他車両の記録に高い走行距離があっても現在走行距離には参照されないことを検証します。
    ///
    /// 責務: 完了・非削除・対象車両以外の走行距離が混入しない境界条件を確認します。
    func testExcludesInProgressDeletedAndOtherVehicleOdometersFromCurrentOdometer() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: nil)
        let records = [
            completed(F.item(F.oil, nextDue: interval), at: F.date(2025, 1, 1), odometer: 10_000),
            F.record(at: F.date(2025, 1, 5), odometer: 90_000, status: .inProgress, items: [F.item(F.filter, .inspection)]),
            F.record(at: F.date(2025, 1, 6), odometer: 95_000, deleted: true, items: [F.item(F.filter, .inspection)]),
            F.record(vehicle: F.vehicleB, at: F.date(2025, 1, 7), odometer: 99_000, items: [F.item(F.filter, .inspection)])
        ]

        let result = statuses(records, current: nil)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].remainingKilometers, 10_000)
        XCTAssertEqual(result[0].level, .ok)
    }

    /// 完了済み・非削除・対象車両であっても損傷記録の走行距離は現在走行距離に採用されないことを検証します。
    ///
    /// 責務: 外部走行距離 `nil` と外部走行距離ありの双方で、高い走行距離を持つ損傷記録が現在値・残距離・段階を汚染しない境界条件を確認します。
    func testExcludesDamageRecordOdometersFromCurrentOdometer() {
        let interval = MaintenanceInterval(kilometers: 10_000, months: nil)
        let oil = completed(F.item(F.oil, nextDue: interval), at: F.date(2025, 1, 1), odometer: 10_000)
        let highDamage = F.damageRecord(
            at: F.date(2025, 1, 10),
            odometer: 99_000,
            items: [F.item(F.pads, .partReplacement, nextDue: MaintenanceInterval(kilometers: 5_000, months: nil))]
        )

        let whenExternalIsNil = statuses([oil, highDamage], current: nil)
        XCTAssertEqual(whenExternalIsNil.count, 1)
        XCTAssertEqual(whenExternalIsNil[0].partID, F.oil)
        XCTAssertEqual(whenExternalIsNil[0].remainingKilometers, 10_000)
        XCTAssertEqual(whenExternalIsNil[0].level, .ok)

        let whenExternalIsPresent = statuses([oil, highDamage], current: 12_000)
        XCTAssertEqual(whenExternalIsPresent.count, 1)
        XCTAssertEqual(whenExternalIsPresent[0].partID, F.oil)
        XCTAssertEqual(whenExternalIsPresent[0].remainingKilometers, 8_000)
        XCTAssertEqual(whenExternalIsPresent[0].level, .ok)

        XCTAssertTrue(statuses([highDamage], current: nil).isEmpty)
    }
}
