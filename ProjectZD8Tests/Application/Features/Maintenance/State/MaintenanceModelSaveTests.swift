import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceModel` の入力チェック付き保存の状態遷移を検証します。
@MainActor
final class MaintenanceModelSaveTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private typealias H = MaintenanceModelHarness

    /// 問題があると保存されず、`draftIssues` に入って入力が続きます。
    ///
    /// 責務: 部品なし・名前なしの明細で保存が拒否されることを確認します。
    func testSaveWithIssuesDoesNotPersist() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        let itemID = try XCTUnwrap(harness.model.state.draft).workItems[0].id

        harness.model.send(.saveRequested)
        try await waitUntil("入力チェックの結果") { !harness.model.state.draftIssues.isEmpty }

        XCTAssertEqual(harness.model.state.draftIssues, [.missingPart(itemID)])
        XCTAssertTrue(harness.repository.savedRecords.isEmpty)
        XCTAssertNotNil(harness.model.state.draft)
        XCTAssertEqual(harness.model.state.phase, .editing)
    }

    /// 問題がなければ保存され、入力が閉じて一覧に反映されます。
    ///
    /// 責務: 保存内容(手入力でない表題は空文字)・状態の戻り・一覧への反映・問題の消去を確認します。
    func testSaveValidDraftPersistsAndReturnsToList() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        harness.model.send(.saveRequested)
        try await waitUntil("入力チェックの結果") { !harness.model.state.draftIssues.isEmpty }
        var fixed = try XCTUnwrap(harness.model.state.draft).workItems[0]
        fixed.customPartName = "自作ステー"
        harness.model.send(.workItemChanged(fixed))

        harness.model.send(.saveRequested)
        try await waitUntil("保存の完了") { harness.model.state.draft == nil && harness.model.state.phase == .idle }

        let saved = try XCTUnwrap(harness.repository.savedRecords.last)
        XCTAssertEqual(saved.title, "")
        XCTAssertEqual(saved.workItems.map(\.customPartName), ["自作ステー"])
        XCTAssertEqual(saved.vehicleID, F.vehicleA)
        XCTAssertTrue(harness.model.state.draftIssues.isEmpty)
        XCTAssertEqual(harness.model.state.records.map(\.id), [saved.id])
    }

    /// 手入力の表題と締結記録は、そのまま保存されます。
    ///
    /// 責務: `isTitleCustomized` が true の表題と `fastenerGroups` が保たれることを確認します。
    func testSaveKeepsCustomTitleAndFastenerGroups() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.part(F.oil, .periodicReplacement)))
        var draft = try XCTUnwrap(harness.model.state.draft)
        draft.title = "冬支度"
        draft.isTitleCustomized = true
        draft.fastenerGroups = [MaintenanceFastenerGroup(name: "ドレンボルト")]
        harness.model.send(.draftChanged(draft))

        harness.model.send(.saveRequested)
        try await waitUntil("保存の完了") { !harness.repository.savedRecords.isEmpty }

        let saved = try XCTUnwrap(harness.repository.savedRecords.last)
        XCTAssertEqual(saved.title, "冬支度")
        XCTAssertTrue(saved.isTitleCustomized)
        XCTAssertEqual(saved.fastenerGroups.map(\.name), ["ドレンボルト"])
    }

    /// 保存に失敗するとエディタ内失敗キーを立て、編集中状態とドラフトを保持します。
    ///
    /// 責務: 保存失敗が成功や一覧エラーとして扱われず、再試行可能な `.editing` に戻ることを確認します。
    func testSaveFailureKeepsDraftAndSetsFailureKey() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.part(F.oil, .periodicReplacement)))
        harness.repository.setSaveFailing(true)

        harness.model.send(.saveRequested)
        try await waitUntil("保存失敗") { harness.model.state.editorFailureKey != nil }

        XCTAssertEqual(harness.model.state.editorFailureKey, "maintenance.error.save")
        XCTAssertNil(harness.model.state.failureKey)
        XCTAssertEqual(harness.model.state.phase, .editing)
        XCTAssertNotNil(harness.model.state.draft)
        XCTAssertTrue(harness.repository.savedRecords.isEmpty)
    }

    /// 既存記録の編集の保存は、同じ記録 ID で上書きします。
    ///
    /// 責務: 記録の増殖がなく、更新日時が現在時刻になることを確認します。
    func testSaveEditedRecordKeepsID() async throws {
        let record = F.record(at: F.date(2025, 1, 1), odometer: 1_000, items: [F.item(F.oil)])
        let harness = try await H.makeLoaded(records: [record])
        harness.model.send(.editRequested(record.id))
        var draft = try XCTUnwrap(harness.model.state.draft)
        draft.notes = "更新"
        harness.model.send(.draftChanged(draft))

        harness.model.send(.saveRequested)
        try await waitUntil("保存の完了") { harness.model.state.draft == nil && harness.model.state.phase == .idle }

        let saved = try XCTUnwrap(harness.repository.savedRecords.last)
        XCTAssertEqual(saved.id, record.id)
        XCTAssertEqual(saved.updatedAt, H.now)
        XCTAssertEqual(harness.model.state.records.map(\.notes), ["更新"])
    }
}
