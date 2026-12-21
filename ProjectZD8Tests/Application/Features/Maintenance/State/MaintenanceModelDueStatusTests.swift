import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceModel` が `state.dueStatuses` を、注入した時刻で計算し直すことを検証します。
///
/// 時刻は `MaintenanceModelHarness.now`(2025-06-01 UTC)、カレンダーは UTC のグレゴリオ暦です。
@MainActor
final class MaintenanceModelDueStatusTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    /// 車両Aの記録です。タイヤは既定の6か月、オイルは距離 10000 km の目安です。
    private func vehicleARecord() -> MaintenanceRecord {
        F.record(at: F.date(2025, 1, 1), odometer: 10_000, items: [
            F.item(F.tires),
            F.item(F.oil, nextDue: MaintenanceInterval(kilometers: 10_000, months: nil))
        ])
    }

    /// 車両Bの記録です。ブレーキパッドは既定の 20000 km です。
    private func vehicleBRecord() -> MaintenanceRecord {
        F.record(vehicle: F.vehicleB, at: F.date(2025, 3, 1), odometer: 5_000, items: [F.item(F.pads)])
    }

    private func statuses(_ harness: MaintenanceModelHarness) -> [MaintenanceCatalogPartID: MaintenanceDueStatus] {
        Dictionary(uniqueKeysWithValues: harness.model.state.dueStatuses.map { ($0.partID, $0) })
    }

    /// 記録の読み込み後に、注入した時刻と記録上の走行距離で残りが計算されます。走行距離がいずれにもなければ距離は使いません。
    ///
    /// 責務: 初回読み込みで `dueStatuses` が埋まり、OBD 未取得時でも記録の走行距離が参照されることを確認します。
    func testLoadedRecordsProduceDueStatuses() async throws {
        let harness = try await MaintenanceModelHarness.makeLoaded(records: [vehicleARecord()])

        let result = statuses(harness)

        XCTAssertEqual(Set(result.keys), [F.tires, F.oil])
        XCTAssertEqual(result[F.tires]?.dueDate, F.date(2025, 7, 1))
        XCTAssertEqual(result[F.tires]?.remainingDays, 30)
        XCTAssertEqual(result[F.tires]?.level, .soon)
        XCTAssertEqual(result[F.oil]?.remainingKilometers, 10_000)
        XCTAssertEqual(result[F.oil]?.level, .ok)

        let noOdometer = F.record(at: F.date(2025, 1, 1), odometer: nil, items: [
            F.item(F.tires),
            F.item(F.oil, nextDue: MaintenanceInterval(kilometers: 10_000, months: nil))
        ])
        let noOdometerHarness = try await MaintenanceModelHarness.makeLoaded(records: [noOdometer])
        XCTAssertEqual(Set(statuses(noOdometerHarness).keys), [F.tires])
    }

    /// 走行距離が変わると、距離の残りを含めて計算し直されます。
    ///
    /// 責務: `odometerReadingsChanged` で再計算されることを確認します。
    func testOdometerChangeRecomputesDueStatuses() async throws {
        let harness = try await MaintenanceModelHarness.makeLoaded(records: [vehicleARecord()])

        harness.model.send(.odometerReadingsChanged([F.vehicleA: 19_000, F.vehicleB: 1]))

        let result = statuses(harness)
        XCTAssertEqual(Set(result.keys), [F.tires, F.oil])
        XCTAssertEqual(result[F.oil]?.remainingKilometers, 1_000)
        XCTAssertEqual(result[F.oil]?.level, .soon)
        XCTAssertEqual(result[F.tires]?.remainingDays, 30)

        harness.model.send(.odometerReadingsChanged([F.vehicleA: 25_000]))

        XCTAssertEqual(statuses(harness)[F.oil]?.remainingKilometers, -5_000)
        XCTAssertEqual(statuses(harness)[F.oil]?.level, .overdue)
    }

    /// 選択車両が変わると、その車両の記録と走行距離で計算し直されます。
    ///
    /// 責務: `vehicleSelected` で再計算されることを確認します。
    func testVehicleSelectionRecomputesDueStatuses() async throws {
        let harness = try await MaintenanceModelHarness.makeLoaded(records: [vehicleARecord(), vehicleBRecord()])
        harness.model.send(.odometerReadingsChanged([F.vehicleA: 19_000, F.vehicleB: 24_000]))
        XCTAssertEqual(Set(statuses(harness).keys), [F.tires, F.oil])

        harness.model.send(.vehiclesChanged([
            VehicleProfile(id: F.vehicleA, vin: "VIN-A", name: "A"),
            VehicleProfile(id: F.vehicleB, vin: "VIN-B", name: "B")
        ]))
        harness.model.send(.vehicleSelected(F.vehicleB))

        let result = statuses(harness)
        XCTAssertEqual(Set(result.keys), [F.pads])
        XCTAssertEqual(result[F.pads]?.dueOdometerKilometers, 25_000)
        XCTAssertEqual(result[F.pads]?.remainingKilometers, 1_000)
        XCTAssertEqual(result[F.pads]?.level, .soon)
    }

    /// 記録のない車両なら空です。
    ///
    /// 責務: 該当なしで空配列になることを確認します。
    func testNoRecordsYieldsEmptyDueStatuses() async throws {
        let harness = try await MaintenanceModelHarness.makeLoaded()

        XCTAssertTrue(harness.model.state.dueStatuses.isEmpty)
    }
}
