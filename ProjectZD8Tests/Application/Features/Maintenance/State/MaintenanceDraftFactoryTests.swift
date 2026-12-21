import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceDraftFactory` の新規入力の初期値を検証します。
final class MaintenanceDraftFactoryTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let viscosity = MaintenanceFieldID(rawValue: "viscosity")

    private func makeDraft(
        _ request: MaintenanceEntryRequest,
        records: [MaintenanceRecord] = [],
        odometerReading: Double? = nil
    ) -> MaintenanceEditorDraft {
        MaintenanceDraftFactory.makeDraft(
            request: request, vehicleID: F.vehicleA, records: records,
            catalog: F.catalog(), odometerReading: odometerReading, now: now
        )
    }

    private func makeItem(_ partID: MaintenanceCatalogPartID?, _ type: MaintenanceWorkType, records: [MaintenanceRecord] = []) -> MaintenanceWorkItem {
        MaintenanceDraftFactory.makeWorkItem(
            partID: partID, workType: type, vehicleID: F.vehicleA, records: records, catalog: F.catalog()
        )
    }

    /// 定番から作ると、定番の明細が順に入ります。
    ///
    /// 責務: 明細の部品と作業の型の並びを確認します。
    func testShortcutRequestCreatesItemsInOrder() {
        let shortcut = MaintenanceEntryShortcut(
            id: "x", localizationKey: "k",
            items: [.init(partID: F.oil, workType: .periodicReplacement), .init(partID: F.filter, workType: .periodicReplacement)]
        )

        let draft = makeDraft(.shortcut(shortcut))

        XCTAssertEqual(draft.workItems.map(\.partID), [F.oil, F.filter])
        XCTAssertTrue(draft.workItems.allSatisfy { $0.workType == .periodicReplacement })
        XCTAssertEqual(draft.vehicleID, F.vehicleA)
        XCTAssertNil(draft.recordID)
    }

    /// 部品指定で作ると、その部品と作業の型の明細が1件入ります。
    ///
    /// 責務: `.part` の明細を確認します。
    func testPartRequestCreatesSingleItem() {
        let draft = makeDraft(.part(F.pads, .inspection))

        XCTAssertEqual(draft.workItems.count, 1)
        XCTAssertEqual(draft.workItems[0].partID, F.pads)
        XCTAssertEqual(draft.workItems[0].workType, .inspection)
    }

    /// 自由記録は部品なし・部品交換の明細1件です。
    ///
    /// 責務: `.freeform` の明細を確認します。
    func testFreeformRequestCreatesPartlessReplacementItem() {
        let draft = makeDraft(.freeform)

        XCTAssertEqual(draft.workItems.count, 1)
        XCTAssertNil(draft.workItems[0].partID)
        XCTAssertEqual(draft.workItems[0].workType, .partReplacement)
        XCTAssertTrue(draft.workItems[0].fieldValues.isEmpty)
        XCTAssertNil(draft.workItems[0].nextDue)
    }

    /// 日時は `now`、表題は自動で、状態は完了です。
    ///
    /// 責務: 共通欄の初期値を確認します。
    func testDraftUsesNowAndAutomaticTitle() {
        let draft = makeDraft(.freeform)

        XCTAssertEqual(draft.performedAt, now)
        XCTAssertFalse(draft.isTitleCustomized)
        XCTAssertEqual(draft.status, .completed)
        XCTAssertFalse(draft.hasUnsavedChanges)
    }

    /// 走行距離は読み取り値を優先します。
    ///
    /// 責務: 読み取り値が記録の最大より優先されることを確認します。
    func testOdometerPrefersReading() {
        let records = [F.record(at: F.date(2025, 1, 1), odometer: 50_000, items: [F.item(F.oil)])]

        XCTAssertEqual(makeDraft(.freeform, records: records, odometerReading: 12_345).odometerKilometers, 12_345)
    }

    /// 読み取り値がなければ同じ車両の記録の最大値を使います。
    ///
    /// 責務: 最大値の選択と、他の車両・走行距離なしの記録を無視することを確認します。
    func testOdometerFallsBackToMaximumOfSameVehicle() {
        let records = [
            F.record(at: F.date(2025, 1, 1), odometer: 30_000, items: [F.item(F.oil)]),
            F.record(at: F.date(2025, 2, 1), odometer: 40_000, items: [F.item(F.oil)]),
            F.record(at: F.date(2025, 3, 1), odometer: nil, items: [F.item(F.oil)]),
            F.record(vehicle: F.vehicleB, at: F.date(2025, 4, 1), odometer: 90_000, items: [F.item(F.oil)])
        ]

        XCTAssertEqual(makeDraft(.freeform, records: records).odometerKilometers, 40_000)
    }

    /// どちらもなければ走行距離は nil です。
    ///
    /// 責務: 読み取り値も記録の距離もない場合を確認します。
    func testOdometerIsNilWithoutSources() {
        let other = [F.record(vehicle: F.vehicleB, at: F.date(2025, 1, 1), odometer: 5_000, items: [F.item(F.oil)])]

        XCTAssertNil(makeDraft(.freeform).odometerKilometers)
        XCTAssertNil(makeDraft(.freeform, records: other).odometerKilometers)
    }

    /// 前回と同じ: 同じ車両・同じ部品の一番新しい明細から項目値を写します。
    ///
    /// 責務: 新しい順の選択と、他の車両・他の部品の明細を使わないことを確認します。
    func testWorkItemCopiesFieldValuesFromNewestSamePartItem() {
        let records = [
            F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil, fieldValues: [viscosity: .text("5W-30")])]),
            F.record(at: F.date(2025, 3, 1), items: [F.item(F.oil, fieldValues: [viscosity: .text("0W-20")])]),
            F.record(at: F.date(2025, 5, 1), items: [F.item(F.filter, fieldValues: [viscosity: .text("other")])]),
            F.record(vehicle: F.vehicleB, at: F.date(2025, 6, 1), items: [F.item(F.oil, fieldValues: [viscosity: .text("B")])])
        ]

        let item = makeItem(F.oil, .periodicReplacement, records: records)

        XCTAssertEqual(item.fieldValues, [viscosity: .text("0W-20")])
    }

    /// 旧形式の項目は写しません。
    ///
    /// 責務: `legacy_component` と `legacy_operation` が除かれることを確認します。
    func testWorkItemDoesNotCopyLegacyFields() {
        let values: [MaintenanceFieldID: MaintenanceFieldValue] = [
            viscosity: .text("5W-30"),
            .legacyComponent: .text("engine_oil"),
            .legacyOperation: .text("replace")
        ]
        let records = [F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil, fieldValues: values)])]

        let item = makeItem(F.oil, .periodicReplacement, records: records)

        XCTAssertEqual(item.fieldValues, [viscosity: .text("5W-30")])
    }

    /// 他の車両の記録だけなら項目値は空です。
    ///
    /// 責務: 他の車両の記録を使わないことを確認します。
    func testWorkItemIgnoresOtherVehicleRecords() {
        let records = [F.record(vehicle: F.vehicleB, at: F.date(2025, 1, 1), items: [F.item(F.oil, fieldValues: [viscosity: .text("B")])])]

        XCTAssertTrue(makeItem(F.oil, .periodicReplacement, records: records).fieldValues.isEmpty)
    }

    /// 次回目安は前回の値を優先します。
    ///
    /// 責務: 前回の `nextDue` がカタログの既定より優先されることを確認します。
    func testNextDuePrefersPreviousItemValue() {
        let previous = MaintenanceInterval(kilometers: 3_000, months: 3)
        let records = [F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil, nextDue: previous)])]

        XCTAssertEqual(makeItem(F.oil, .periodicReplacement, records: records).nextDue, previous)
    }

    /// 前回がなければカタログの既定、既定もなければ nil です。
    ///
    /// 責務: 次回目安の3段目までの優先順を確認します。
    func testNextDueFallsBackToCatalogDefaultThenNil() {
        XCTAssertEqual(
            makeItem(F.oil, .periodicReplacement).nextDue,
            MaintenanceInterval(kilometers: 10_000, months: 12)
        )
        XCTAssertNil(makeItem(F.filter, .periodicReplacement).nextDue)
        XCTAssertNil(makeItem(nil, .partReplacement).nextDue)
    }

    /// 前回の明細に目安がなければカタログの既定を使います。
    ///
    /// 責務: 前回の `nextDue` が nil のときの既定への切り替えを確認します。
    func testNextDueUsesDefaultWhenPreviousHasNone() {
        let records = [F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil, nextDue: nil)])]

        XCTAssertEqual(
            makeItem(F.oil, .periodicReplacement, records: records).nextDue,
            MaintenanceInterval(kilometers: 10_000, months: 12)
        )
    }
}
