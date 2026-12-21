import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceModel` の損傷の記録の作成と入力チェック付き保存を検証します。
@MainActor
final class MaintenanceModelDamageTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private typealias H = MaintenanceModelHarness

    /// `createRequested(.damage)` で、明細なしの損傷の入力が開きます。
    ///
    /// 責務: 入力フェーズへの遷移と初期値を確認します。
    func testCreateDamageOpensDamageEditor() async throws {
        let harness = try await H.makeLoaded()

        harness.model.send(.createRequested(.damage))

        let draft = try XCTUnwrap(harness.model.state.draft)
        XCTAssertEqual(harness.model.state.phase, .editing)
        XCTAssertTrue(draft.isDamageReport)
        XCTAssertEqual(draft.damage, MaintenanceDamageReport())
        XCTAssertTrue(draft.workItems.isEmpty)
        XCTAssertEqual(draft.vehicleID, F.vehicleA)
        XCTAssertEqual(draft.performedAt, H.now)
    }

    /// 場所と種類がなければ保存されず、問題が入って入力が続きます。
    ///
    /// 責務: 2つの問題と、保存先が呼ばれないことを確認します。
    func testSaveWithoutLocationAndKindDoesNotPersist() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.damage))

        harness.model.send(.saveRequested)
        try await waitUntil("入力チェックの結果") { !harness.model.state.draftIssues.isEmpty }

        XCTAssertEqual(harness.model.state.draftIssues, [.missingDamageLocation, .missingDamageKind])
        XCTAssertTrue(harness.repository.savedRecords.isEmpty)
        XCTAssertNotNil(harness.model.state.draft)
        XCTAssertEqual(harness.model.state.phase, .editing)
    }

    /// 場所と種類を入れれば保存され、損傷の記録として一覧に入ります。
    ///
    /// 責務: 保存内容・入力の終了・問題の消去を確認します。
    func testSaveFilledDamagePersistsAsDamageRecord() async throws {
        let harness = try await H.makeLoaded()
        harness.model.send(.createRequested(.damage))
        harness.model.send(.saveRequested)
        try await waitUntil("入力チェックの結果") { !harness.model.state.draftIssues.isEmpty }
        var draft = try XCTUnwrap(harness.model.state.draft)
        var report = MaintenanceDamageReport()
        report.locations = [.leftFrontDoor]
        report.kind = .doorDing
        draft.damage = report
        harness.model.send(.draftChanged(draft))

        harness.model.send(.saveRequested)
        try await waitUntil("保存の完了") { harness.model.state.draft == nil && harness.model.state.phase == .idle }

        let saved = try XCTUnwrap(harness.repository.savedRecords.last)
        XCTAssertTrue(saved.isDamageReport)
        XCTAssertEqual(saved.damage?.locations, [.leftFrontDoor])
        XCTAssertEqual(saved.damage?.kind, .doorDing)
        XCTAssertTrue(saved.workItems.isEmpty)
        XCTAssertEqual(saved.vehicleID, F.vehicleA)
        XCTAssertTrue(harness.model.state.draftIssues.isEmpty)
        XCTAssertEqual(harness.model.state.records.map(\.id), [saved.id])
        XCTAssertEqual(harness.model.state.unrepairedDamageMarkers.map(\.location), [.leftFrontDoor])
    }
}
