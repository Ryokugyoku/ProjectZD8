import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceEditorDraft` の未保存判定と記録への変換を検証します。
final class MaintenanceEditorDraftTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// 作った直後は未保存の変更がありません。
    ///
    /// 責務: 新規入力と既存記録からの入力の両方が false であることを確認します。
    func testFreshDraftHasNoUnsavedChanges() {
        let record = F.record(at: F.date(2025, 1, 1), odometer: 1_000, items: [F.item(F.oil)])

        XCTAssertFalse(MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now).hasUnsavedChanges)
        XCTAssertFalse(MaintenanceEditorDraft(record: record).hasUnsavedChanges)
    }

    /// 変更すると true、元に戻すと false に戻ります。
    ///
    /// 責務: 共通欄の変更と復元を確認します。
    func testChangingAndRevertingTogglesUnsavedChanges() {
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now)

        draft.notes = "メモ"
        XCTAssertTrue(draft.hasUnsavedChanges)

        draft.notes = ""
        XCTAssertFalse(draft.hasUnsavedChanges)
    }

    /// 明細の追加と削除も変更として数えます。
    ///
    /// 責務: 明細の増減と復元を確認します。
    func testWorkItemChangesCountAsUnsaved() {
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now)
        let item = F.item(F.oil)

        draft.workItems.append(item)
        XCTAssertTrue(draft.hasUnsavedChanges)

        draft.workItems.removeAll { $0.id == item.id }
        XCTAssertFalse(draft.hasUnsavedChanges)
    }

    /// 既存記録の編集でも、変更の有無が元の記録との差で決まります。
    ///
    /// 責務: 走行距離の変更と復元を確認します。
    func testEditingExistingRecordComparesAgainstOriginal() {
        var draft = MaintenanceEditorDraft(record: F.record(at: F.date(2025, 1, 1), odometer: 1_000, items: [F.item(F.oil)]))

        draft.odometerKilometers = 2_000
        XCTAssertTrue(draft.hasUnsavedChanges)

        draft.odometerKilometers = 1_000
        XCTAssertFalse(draft.hasUnsavedChanges)
    }

    /// 手入力でない表題は空文字で保存します。
    ///
    /// 責務: 自動表題の記録の表題が空になることを確認します。
    func testMakeRecordUsesEmptyTitleWhenNotCustomized() {
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now)
        draft.title = "残っている文字列"
        draft.isTitleCustomized = false

        let record = draft.makeRecord(updatedAt: now)

        XCTAssertEqual(record.title, "")
        XCTAssertFalse(record.isTitleCustomized)
    }

    /// 手入力の表題はそのまま保ちます。
    ///
    /// 責務: 手入力の表題と共通欄が記録へ写ることを確認します。
    func testMakeRecordKeepsCustomTitleAndFields() {
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now)
        draft.title = "冬支度"
        draft.isTitleCustomized = true
        draft.odometerKilometers = 1_234
        draft.workItems = [F.item(F.oil)]
        let later = now.addingTimeInterval(60)

        let record = draft.makeRecord(updatedAt: later)

        XCTAssertEqual(record.title, "冬支度")
        XCTAssertTrue(record.isTitleCustomized)
        XCTAssertEqual(record.vehicleID, F.vehicleA)
        XCTAssertEqual(record.odometerKilometers, 1_234)
        XCTAssertEqual(record.workItems, draft.workItems)
        XCTAssertEqual(record.updatedAt, later)
        XCTAssertEqual(record.createdAt, now)
    }

    /// 締結記録は軽い作業だけの記録でも捨てずに保ちます。
    ///
    /// 責務: `fastenerGroups` が変換でそのまま残ることを確認します。
    func testMakeRecordKeepsFastenerGroups() {
        let group = MaintenanceFastenerGroup(name: "ヘッドボルト")
        var draft = MaintenanceEditorDraft(vehicleID: F.vehicleA, now: now)
        draft.workItems = [F.item(F.oil)]
        draft.fastenerGroups = [group]

        XCTAssertEqual(draft.makeRecord(updatedAt: now).fastenerGroups, [group])
    }

    /// 既存記録から作った入力は同じ記録 ID で保存します。
    ///
    /// 責務: 記録 ID が保たれることを確認します。
    func testMakeRecordKeepsIDWhenEditing() {
        let original = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])

        XCTAssertEqual(MaintenanceEditorDraft(record: original).makeRecord(updatedAt: now).id, original.id)
    }
}
