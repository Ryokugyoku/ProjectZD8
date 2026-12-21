import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `MaintenanceModel` の確認つきの取り消しと削除の状態遷移を検証します。
@MainActor
final class MaintenanceModelConfirmationTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private typealias H = MaintenanceModelHarness

    /// 未保存の変更がなければ、取り消しは確認なしですぐ閉じます。
    ///
    /// 責務: 確認が出ないことと入力が閉じることを確認します。
    func testCancelWithoutChangesClosesImmediately() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))

        harness.model.send(.editingCancelled)

        XCTAssertNil(harness.model.state.draft)
        XCTAssertNil(harness.model.state.pendingConfirmation)
        XCTAssertEqual(harness.model.state.phase, .idle)
    }

    /// 未保存の変更があれば、取り消しは確認を出し、入力は開いたままです。
    ///
    /// 責務: `discardChanges` の確認が出ることを確認します。
    func testCancelWithChangesAsksConfirmation() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        harness.model.send(.workItemAdded(F.oil, .periodicReplacement))

        harness.model.send(.editingCancelled)

        XCTAssertEqual(harness.model.state.pendingConfirmation, .discardChanges(next: .close))
        XCTAssertNotNil(harness.model.state.draft)
        XCTAssertEqual(harness.model.state.phase, .editing)
    }

    /// 破棄の確認を受け入れると、入力が閉じて確認も消えます。
    ///
    /// 責務: `confirmationAccepted` による破棄を確認します。
    func testAcceptingDiscardClosesEditor() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        harness.model.send(.workItemAdded(F.oil, .periodicReplacement))
        harness.model.send(.editingCancelled)

        harness.model.send(.confirmationAccepted)

        XCTAssertNil(harness.model.state.draft)
        XCTAssertNil(harness.model.state.pendingConfirmation)
        XCTAssertEqual(harness.model.state.phase, .idle)
        XCTAssertTrue(harness.repository.savedRecords.isEmpty)
    }

    /// 破棄の確認を取り消すと、確認だけが消えて編集を続けられます。
    ///
    /// 責務: `confirmationDismissed` で内容が保たれることを確認します。
    func testDismissingDiscardKeepsEditing() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.freeform))
        harness.model.send(.workItemAdded(F.oil, .periodicReplacement))
        let before = harness.model.state.draft
        harness.model.send(.editingCancelled)

        harness.model.send(.confirmationDismissed)

        XCTAssertNil(harness.model.state.pendingConfirmation)
        XCTAssertEqual(harness.model.state.draft, before)
        XCTAssertEqual(harness.model.state.phase, .editing)
    }

    /// 削除は常に確認を出し、確認の前には何も保存しません。
    ///
    /// 責務: `delete(id)` の確認が出て、保存が起きないことを確認します。
    func testDeleteRequestedAsksConfirmationWithoutSaving() async throws {
        let record = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let harness = try await H.makeLoaded(records: [record])

        harness.model.send(.deleteRequested(record.id))

        XCTAssertEqual(harness.model.state.pendingConfirmation, .delete(record.id))
        XCTAssertTrue(harness.repository.savedRecords.isEmpty)
        XCTAssertEqual(harness.model.state.records.map(\.id), [record.id])
    }

    /// 削除の確認を受け入れると、墓石として保存され、一覧から消えます。
    ///
    /// 責務: `deletedAt` と `updatedAt` が現在時刻の記録が保存され、入力が閉じることを確認します。
    func testAcceptingDeleteSavesTombstone() async throws {
        let record = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let harness = try await H.makeLoaded(records: [record])
        harness.model.send(.editRequested(record.id))
        harness.model.send(.deleteRequested(record.id))

        harness.model.send(.confirmationAccepted)
        try await waitUntil("削除の保存") { harness.model.state.records.isEmpty && harness.model.state.phase == .idle }

        let tombstone = try XCTUnwrap(harness.repository.savedRecords.last)
        XCTAssertEqual(tombstone.id, record.id)
        XCTAssertEqual(tombstone.deletedAt, H.now)
        XCTAssertEqual(tombstone.updatedAt, H.now)
        XCTAssertNil(harness.model.state.pendingConfirmation)
        XCTAssertNil(harness.model.state.draft)
    }

    /// 削除の確認を取り消すと、何も保存されず記録も残ります。
    ///
    /// 責務: `confirmationDismissed` が削除を実行しないことを確認します。
    func testDismissingDeleteKeepsRecord() async throws {
        let record = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let harness = try await H.makeLoaded(records: [record])
        harness.model.send(.deleteRequested(record.id))

        harness.model.send(.confirmationDismissed)

        XCTAssertNil(harness.model.state.pendingConfirmation)
        XCTAssertTrue(harness.repository.savedRecords.isEmpty)
        XCTAssertEqual(harness.model.state.records.map(\.id), [record.id])
    }

    /// 削除に失敗すると失敗キーが立ち、記録は残ります。
    ///
    /// 責務: 削除失敗が成功として扱われないことを確認します。
    func testDeleteFailureSetsFailureKey() async throws {
        let record = F.record(at: F.date(2025, 1, 1), items: [F.item(F.oil)])
        let harness = try await H.makeLoaded(records: [record])
        harness.repository.setSaveFailing(true)
        harness.model.send(.deleteRequested(record.id))

        harness.model.send(.confirmationAccepted)
        try await waitUntil("削除失敗") { harness.model.state.failureKey != nil }

        XCTAssertEqual(harness.model.state.failureKey, "maintenance.error.delete")
        XCTAssertEqual(harness.model.state.records.map(\.id), [record.id])
    }
}
