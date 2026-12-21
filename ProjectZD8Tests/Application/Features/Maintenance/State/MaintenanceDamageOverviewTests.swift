import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 未修理の傷の印・修理の記録の候補・場所の入り切りを検証します。
final class MaintenanceDamageOverviewTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    private func unrepaired(_ records: [MaintenanceRecord], vehicle: VehicleID = F.vehicleA) -> [MaintenanceDamageMarker] {
        MaintenanceDamageOverview.unrepaired(records: records, vehicleID: vehicle)
    }

    /// 修理済み・削除済み・他の車両・通常の記録は印になりません。修理予定は含みます。
    ///
    /// 責務: 印の対象の選び方を確認します。
    func testUnrepairedSelectsTargets() {
        let open = F.damageRecord(at: F.date(2025, 1, 1), status: .unrepaired)
        let scheduled = F.damageRecord(at: F.date(2025, 1, 2), status: .repairScheduled)
        let repaired = F.damageRecord(at: F.date(2025, 1, 3), status: .repaired)
        let deleted = F.damageRecord(at: F.date(2025, 1, 4), deleted: true)
        let other = F.damageRecord(vehicle: F.vehicleB, at: F.date(2025, 1, 5))
        let normal = F.record(at: F.date(2025, 1, 6), items: [F.item(F.oil)])

        let markers = unrepaired([open, scheduled, repaired, deleted, other, normal])

        XCTAssertEqual(Set(markers.map(\.recordID)), [open.id, scheduled.id])
    }

    /// 印は場所ごとに1つで、種類と発見日時を持ちます。
    ///
    /// 責務: 1記録の複数の場所が場所の数だけの印になることを確認します。
    func testMarkerPerLocationCarriesKindAndDate() {
        let record = F.damageRecord(at: F.date(2025, 2, 1), locations: [.roof, .hood], kind: .crack)

        let markers = unrepaired([record])

        XCTAssertEqual(markers.map(\.location), [.roof, .hood])
        XCTAssertTrue(markers.allSatisfy { $0.recordID == record.id && $0.kind == .crack && $0.discoveredAt == F.date(2025, 2, 1) })
    }

    /// 種類が nil の記録の印は、種類が nil です。
    ///
    /// 責務: 種類なしを保つことを確認します。
    func testMarkerKindCanBeNil() {
        XCTAssertNil(unrepaired([F.damageRecord(at: F.date(2025, 2, 1), kind: nil)]).first?.kind)
    }

    /// 並びは発見日時の新しい順で、同じ記録では場所の順です。
    ///
    /// 責務: 記録をまたぐ順と記録内の順を確認します。
    func testMarkersAreNewestFirstThenLocationOrder() {
        let older = F.damageRecord(at: F.date(2025, 1, 1), locations: [.trunk])
        let newer = F.damageRecord(at: F.date(2025, 3, 1), locations: [.leftMirror, .frontBumper])

        let markers = unrepaired([older, newer])

        XCTAssertEqual(markers.map(\.recordID), [newer.id, newer.id, older.id])
        XCTAssertEqual(markers.map(\.location), [.leftMirror, .frontBumper, .trunk])
    }

    /// 印の `id` は「記録ID-場所の raw value」で、重なりません。
    ///
    /// 責務: 一意な識別子の形を確認します。
    func testMarkerIdentifier() {
        let record = F.damageRecord(at: F.date(2025, 1, 1), locations: [.hood, .roof])

        let markers = unrepaired([record])

        XCTAssertEqual(markers.map(\.id), [
            "\(record.id.rawValue.uuidString)-hood",
            "\(record.id.rawValue.uuidString)-roof"
        ])
        XCTAssertEqual(Set(markers.map(\.id)).count, 2)
    }

    /// 損傷の記録がなければ印はありません。
    ///
    /// 責務: 空の入力を確認します。
    func testNoRecordsNoMarkers() {
        XCTAssertTrue(unrepaired([]).isEmpty)
    }

    /// `MaintenanceState.unrepairedDamageMarkers` は選択車両の印を返します。
    ///
    /// 責務: 状態の計算プロパティが車両で絞ることを確認します。
    @MainActor
    func testStateMarkersFollowSelectedVehicle() {
        let mine = F.damageRecord(at: F.date(2025, 1, 1))
        let other = F.damageRecord(vehicle: F.vehicleB, at: F.date(2025, 1, 2))
        var state = MaintenanceState()
        state.records = [mine, other]

        XCTAssertTrue(state.unrepairedDamageMarkers.isEmpty)
        state.selectedVehicleID = F.vehicleA
        XCTAssertEqual(state.unrepairedDamageMarkers.map(\.recordID), [mine.id])
        state.selectedVehicleID = F.vehicleB
        XCTAssertEqual(state.unrepairedDamageMarkers.map(\.recordID), [other.id])
    }

    /// 修理の記録の候補は、損傷でない・同じ車両・削除されていない記録を新しい順に返します。
    ///
    /// 責務: 損傷の記録・他の車両・削除済み・除外 ID が除かれ、並びが新しい順であることを確認します。
    func testRepairCandidatesSelectionAndOrder() {
        let older = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let newer = F.record(at: F.date(2025, 3, 1), items: [F.item(F.pads)])
        let excluded = F.record(at: F.date(2025, 4, 1), items: [F.item(F.plug)])
        let damage = F.damageRecord(at: F.date(2025, 5, 1))
        let other = F.record(vehicle: F.vehicleB, at: F.date(2025, 6, 1), items: [F.item(F.oil)])
        let deleted = F.record(at: F.date(2025, 7, 1), deleted: true, items: [F.item(F.oil)])

        let result = MaintenanceDamageRepairCandidates.records(
            records: [older, other, excluded, damage, deleted, newer], vehicleID: F.vehicleA, excluding: excluded.id
        )

        XCTAssertEqual(result.map(\.id), [newer.id, older.id])
    }

    /// 除外する ID が nil なら、何も除外しません。
    ///
    /// 責務: 新規入力(編集中の記録なし)の場合を確認します。
    func testRepairCandidatesWithoutExclusion() {
        let record = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])

        let result = MaintenanceDamageRepairCandidates.records(records: [record], vehicleID: F.vehicleA, excluding: nil)

        XCTAssertEqual(result.map(\.id), [record.id])
    }

    /// 場所の入り切り: なければ末尾に足し、あれば外します。
    ///
    /// 責務: 足す・外す・順序・他の項目を変えないことを確認します。
    func testToggledAddsAppendsAndRemoves() {
        var report = MaintenanceDamageReport()
        report.kind = .dent
        report.discoveredPlace = "自宅"

        let first = MaintenanceDamageEditing.toggled(report, location: .roof)
        let second = MaintenanceDamageEditing.toggled(first, location: .hood)
        let third = MaintenanceDamageEditing.toggled(second, location: .trunk)
        XCTAssertEqual(third.locations, [.roof, .hood, .trunk])

        let removed = MaintenanceDamageEditing.toggled(third, location: .hood)
        XCTAssertEqual(removed.locations, [.roof, .trunk])
        XCTAssertEqual(removed.kind, .dent)
        XCTAssertEqual(removed.discoveredPlace, "自宅")
        XCTAssertEqual(MaintenanceDamageEditing.toggled(removed, location: .hood).locations, [.roof, .trunk, .hood])
    }

    /// 同じ場所を2回入り切りすると元に戻り、最後の1つを外すと空になります。
    ///
    /// 責務: 往復と空への遷移を確認します。
    func testToggledTwiceRestoresAndCanEmpty() {
        let report = MaintenanceDamageReport()

        let on = MaintenanceDamageEditing.toggled(report, location: .wheels)
        XCTAssertEqual(on.locations, [.wheels])
        XCTAssertEqual(MaintenanceDamageEditing.toggled(on, location: .wheels), report)
    }
}
