import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `MaintenanceModel` の作成・明細操作・絞り込み系 Action の状態遷移を検証します。
@MainActor
final class MaintenanceModelCreationTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private typealias H = MaintenanceModelHarness

    /// 自由記録で作成すると、部品なしの明細1件の入力が開きます。
    ///
    /// 責務: 入力フェーズへの遷移と初期値を確認します。
    func testCreateFreeformOpensEditor() async throws {
        let harness = try await H.makeLoaded()

        harness.model.send(.createRequested(.freeform))

        let draft = try XCTUnwrap(harness.model.state.draft)
        XCTAssertEqual(harness.model.state.phase, .editing)
        XCTAssertNil(harness.model.state.failureKey)
        XCTAssertEqual(draft.vehicleID, F.vehicleA)
        XCTAssertEqual(draft.performedAt, H.now)
        XCTAssertEqual(draft.workItems.count, 1)
        XCTAssertNil(draft.workItems[0].partID)
    }

    /// 部品指定で作成すると、その部品と作業の型の明細が入ります。
    ///
    /// 責務: `.part` の作成を確認します。
    func testCreatePartRequestAddsThatItem() async throws {
        let harness = try await H.makeLoaded()

        harness.model.send(.createRequested(.part(F.pads, .inspection)))

        let items = try XCTUnwrap(harness.model.state.draft).workItems
        XCTAssertEqual(items.map(\.partID), [F.pads])
        XCTAssertEqual(items.map(\.workType), [.inspection])
    }

    /// 定番で作成すると、定番の明細が順に入ります。
    ///
    /// 責務: `.shortcut` の作成を確認します。
    func testCreateShortcutRequestAddsItemsInOrder() async throws {
        let harness = try await H.makeLoaded()
        let shortcut = MaintenanceEntryShortcut(
            id: "x", localizationKey: "k",
            items: [.init(partID: F.oil, workType: .periodicReplacement), .init(partID: F.filter, workType: .periodicReplacement)]
        )

        harness.model.send(.createRequested(.shortcut(shortcut)))

        XCTAssertEqual(try XCTUnwrap(harness.model.state.draft).workItems.map(\.partID), [F.oil, F.filter])
    }

    /// 車両が未選択の作成は失敗キーを立てて入力を開きません。
    ///
    /// 責務: 車両なしの作成が失敗として表れることを確認します。
    func testCreateWithoutVehicleFails() {
        let harness = H.makeUnloaded()

        harness.model.send(.createRequested(.freeform))

        XCTAssertNil(harness.model.state.draft)
        XCTAssertEqual(harness.model.state.failureKey, "maintenance.error.vehicle_required")
        XCTAssertNotEqual(harness.model.state.phase, .editing)
    }

    /// 新規作成の走行距離は、読み取り値があればそれを使います。
    ///
    /// 責務: `odometerReadingsChanged` が状態へ入り、作成の初期値になることを確認します。
    func testCreateUsesOdometerReading() async throws {
        let record = F.record(at: F.date(2025, 1, 1), odometer: 40_000, items: [F.item(F.oil)])
        let harness = try await H.makeLoaded(records: [record])

        harness.model.send(.odometerReadingsChanged([F.vehicleA: 45_678]))
        harness.model.send(.createRequested(.freeform))

        XCTAssertEqual(harness.model.state.odometerReadings, [F.vehicleA: 45_678])
        XCTAssertEqual(harness.model.state.draft?.odometerKilometers, 45_678)
    }

    /// 読み取り値がなければ同じ車両の記録の最大値、どちらもなければ nil です。
    ///
    /// 責務: 走行距離の初期値の代替順をモデル経由で確認します。
    func testCreateFallsBackToRecordMaximumThenNil() async throws {
        let record = F.record(at: F.date(2025, 1, 1), odometer: 40_000, items: [F.item(F.oil)])
        let withRecord = try await H.makeLoaded(records: [record])
        let withoutRecord = try await H.makeLoaded()

        withRecord.model.send(.createRequested(.freeform))
        withoutRecord.model.send(.createRequested(.freeform))

        XCTAssertEqual(withRecord.model.state.draft?.odometerKilometers, 40_000)
        XCTAssertNil(withoutRecord.model.state.draft?.odometerKilometers)
    }

    /// 明細の追加は末尾に部品と作業の型つきの明細を足します。
    ///
    /// 責務: `workItemAdded` の部品ありと部品なしを確認します。
    func testWorkItemAddedAppendsItems() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.part(F.oil, .periodicReplacement)))

        harness.model.send(.workItemAdded(F.tires, .partReplacement))
        harness.model.send(.workItemAdded(nil, .installation))

        let items = try XCTUnwrap(harness.model.state.draft).workItems
        XCTAssertEqual(items.map(\.partID), [F.oil, F.tires, nil])
        XCTAssertEqual(items.map(\.workType), [.periodicReplacement, .partReplacement, .installation])
    }

    /// 明細の変更は id が同じ明細を置き換えます。
    ///
    /// 責務: 対象の明細だけが変わり、順序と他の明細は保たれることを確認します。
    func testWorkItemChangedReplacesByID() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.part(F.oil, .periodicReplacement)))
        harness.model.send(.workItemAdded(F.tires, .periodicReplacement))
        var changed = try XCTUnwrap(harness.model.state.draft).workItems[0]
        changed.notes = "変更後"

        harness.model.send(.workItemChanged(changed))

        let items = try XCTUnwrap(harness.model.state.draft).workItems
        XCTAssertEqual(items.map(\.partID), [F.oil, F.tires])
        XCTAssertEqual(items[0].notes, "変更後")
        XCTAssertEqual(items[1].notes, "")
    }

    /// 明細の削除は id が同じ明細だけを除きます。
    ///
    /// 責務: `workItemRemoved` を確認します。
    func testWorkItemRemovedDeletesByID() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.part(F.oil, .periodicReplacement)))
        harness.model.send(.workItemAdded(F.tires, .periodicReplacement))
        let firstID = try XCTUnwrap(harness.model.state.draft).workItems[0].id

        harness.model.send(.workItemRemoved(firstID))

        XCTAssertEqual(try XCTUnwrap(harness.model.state.draft).workItems.map(\.partID), [F.tires])
    }

    /// 領域の絞り込みと部品別履歴の指定が状態に入り、解除もできます。
    ///
    /// 責務: `areaFilterChanged` と `partHistoryRequested` を確認します。
    func testAreaFilterAndPartHistoryAreSetAndCleared() async throws {
        let harness = try await H.makeLoaded()

        harness.model.send(.areaFilterChanged("engine"))
        harness.model.send(.partHistoryRequested(F.oil))
        XCTAssertEqual(harness.model.state.areaFilter, "engine")
        XCTAssertEqual(harness.model.state.historyPartID, F.oil)

        harness.model.send(.areaFilterChanged(nil))
        harness.model.send(.partHistoryRequested(nil))
        XCTAssertNil(harness.model.state.areaFilter)
        XCTAssertNil(harness.model.state.historyPartID)
    }

    /// 既存の記録の編集を始めると、その内容の入力が開き、未保存の変更はありません。
    ///
    /// 責務: `editRequested` を確認します。
    func testEditRequestedOpensRecordWithoutChanges() async throws {
        let record = F.record(at: F.date(2025, 1, 1), odometer: 1_000, items: [F.item(F.oil)])
        let harness = try await H.makeLoaded(records: [record])

        harness.model.send(.editRequested(record.id))

        let draft = try XCTUnwrap(harness.model.state.draft)
        XCTAssertEqual(draft.recordID, record.id)
        XCTAssertEqual(draft.odometerKilometers, 1_000)
        XCTAssertFalse(draft.hasUnsavedChanges)
        XCTAssertEqual(harness.model.state.phase, .editing)
    }
}
