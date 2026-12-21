import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceConfirmationTransitions` / `MaintenanceDraftTransitions` / `MaintenanceListTransitions` の未保存破棄ガードを検証します。
@MainActor
final class MaintenanceConfirmationTransitionsTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures

    /// `MaintenancePendingConfirmation` の各ケースが正しいローカライズキーを返すことを検証します。
    ///
    /// 責務: `.discardChanges` と `.delete` の確認ダイアログ用キーの網羅を確認します。
    func testPendingConfirmationLocalizationKeys() {
        let discard = MaintenancePendingConfirmation.discardChanges(next: .close)
        XCTAssertEqual(discard.titleKey, "maintenance.confirm.discard.title")
        XCTAssertEqual(discard.messageKey, "maintenance.confirm.discard.message")
        XCTAssertEqual(discard.actionKey, "maintenance.confirm.discard.action")
        XCTAssertEqual(discard.dismissKey, "maintenance.confirm.discard.cancel")

        let delete = MaintenancePendingConfirmation.delete(MaintenanceRecordID())
        XCTAssertEqual(delete.titleKey, "maintenance.confirm.delete.title")
        XCTAssertEqual(delete.messageKey, "maintenance.confirm.delete.message")
        XCTAssertEqual(delete.actionKey, "maintenance.confirm.delete.action")
        XCTAssertEqual(delete.dismissKey, "maintenance.confirm.delete.cancel")
    }

    /// 未保存変更がある編集中の別記録選択・新規作成・車両切替・閉じるで `.discardChanges(next:)` へ遷移し、承認後に保留遷移が実行されることを検証します。
    ///
    /// 責務: Issue #44 ② の未保存ガード全 4 遷移と `.confirmationAccepted` 後の遷移実行を確認します。
    func testUnsavedChangesGuardsAllTransitionsAndExecutesAcceptedNext() {
        let now = F.date(2025, 6, 1)
        let recordA = F.record(vehicle: F.vehicleA, at: F.date(2025, 5, 1), items: [F.item(F.oil)])
        let recordB = F.record(vehicle: F.vehicleA, at: F.date(2025, 5, 2), items: [F.item(F.pads)])

        // 1. 別記録編集切替 (.edit)
        var state = makeState(records: [recordA, recordB])
        apply(.editRequested(recordA.id), to: &state, now: now)
        state.draft?.notes = "未保存メモ"
        apply(.editRequested(recordB.id), to: &state, now: now)
        XCTAssertEqual(state.pendingConfirmation, .discardChanges(next: .edit(recordB.id)))
        XCTAssertEqual(state.draft?.recordID, recordA.id)

        let acceptedEdit = MaintenanceConfirmationTransitions.takeAccepted(from: &state)
        XCTAssertNil(state.pendingConfirmation)
        if case let .discardChanges(next) = acceptedEdit {
            let leftEditing = MaintenanceConfirmationTransitions.applyDiscardTransition(next, to: &state, now: now)
            XCTAssertFalse(leftEditing)
        } else {
            XCTFail("discardChanges(.edit) が返る必要があります")
        }
        XCTAssertEqual(state.draft?.recordID, recordB.id)
        XCTAssertEqual(state.selectedRecordID, recordB.id)
        XCTAssertEqual(state.phase, .editing)

        // 2. 新規作成切替 (.create)
        state.draft?.notes = "さらに変更"
        apply(.createRequested(.freeform), to: &state, now: now)
        XCTAssertEqual(state.pendingConfirmation, .discardChanges(next: .create(.freeform)))
        if case let .discardChanges(next) = MaintenanceConfirmationTransitions.takeAccepted(from: &state) {
            let leftEditing = MaintenanceConfirmationTransitions.applyDiscardTransition(next, to: &state, now: now)
            XCTAssertFalse(leftEditing)
        } else {
            XCTFail("discardChanges(.create) が返る必要があります")
        }
        XCTAssertNotNil(state.draft)
        XCTAssertNil(state.draft?.recordID)

        // 3. 別車両切替 (.selectVehicle)
        state.draft?.notes = "車両切替前に変更"
        apply(.vehicleSelected(F.vehicleB), to: &state, now: now)
        XCTAssertEqual(state.pendingConfirmation, .discardChanges(next: .selectVehicle(F.vehicleB)))
        XCTAssertEqual(state.selectedVehicleID, F.vehicleA)
        if case let .discardChanges(next) = MaintenanceConfirmationTransitions.takeAccepted(from: &state) {
            let leftEditing = MaintenanceConfirmationTransitions.applyDiscardTransition(next, to: &state, now: now)
            XCTAssertTrue(leftEditing)
        } else {
            XCTFail("discardChanges(.selectVehicle) が返る必要があります")
        }
        XCTAssertNil(state.draft)
        XCTAssertEqual(state.selectedVehicleID, F.vehicleB)
        XCTAssertNil(state.selectedRecordID)
        XCTAssertEqual(state.phase, .idle)

        // 4. 閉じる (.close)
        apply(.vehicleSelected(F.vehicleA), to: &state, now: now)
        apply(.editRequested(recordA.id), to: &state, now: now)
        state.draft?.notes = "閉鎖前変更"
        apply(.editingCancelled, to: &state, now: now)
        XCTAssertEqual(state.pendingConfirmation, .discardChanges(next: .close))
        if case let .discardChanges(next) = MaintenanceConfirmationTransitions.takeAccepted(from: &state) {
            let leftEditing = MaintenanceConfirmationTransitions.applyDiscardTransition(next, to: &state, now: now)
            XCTAssertTrue(leftEditing)
        } else {
            XCTFail("discardChanges(.close) が返る必要があります")
        }
        XCTAssertNil(state.draft)
        XCTAssertEqual(state.phase, .idle)
    }

    /// 未変更編集中は確認なしで即時切替され、同一記録・同一車両の再選択は no-op になることを検証します。
    ///
    /// 責務: `hasUnsavedChanges == false` 時の即時遷移と不要確認の抑止を確認します。
    func testUnchangedDraftSwitchesWithoutConfirmationAndSameSelectionIsNoOp() throws {
        let now = F.date(2025, 6, 1)
        let recordA = F.record(vehicle: F.vehicleA, at: F.date(2025, 5, 1), items: [F.item(F.oil)])
        let recordB = F.record(vehicle: F.vehicleA, at: F.date(2025, 5, 2), items: [F.item(F.pads)])
        var state = makeState(records: [recordA, recordB])

        apply(.editRequested(recordA.id), to: &state, now: now)
        let initialSessionID = state.editingSessionID
        state.draft?.notes = "変更ありでも同一選択は無視"

        // 同一記録選択・同一車両選択は no-op
        apply(.editRequested(recordA.id), to: &state, now: now)
        apply(.vehicleSelected(F.vehicleA), to: &state, now: now)
        XCTAssertNil(state.pendingConfirmation)
        XCTAssertEqual(state.editingSessionID, initialSessionID)

        // 未変更へ戻して別記録・新規・別車両へ即時遷移
        state.draft?.notes = ""
        XCTAssertFalse(try XCTUnwrap(state.draft?.hasUnsavedChanges))

        apply(.editRequested(recordB.id), to: &state, now: now)
        XCTAssertNil(state.pendingConfirmation)
        XCTAssertEqual(state.draft?.recordID, recordB.id)

        apply(.createRequested(.freeform), to: &state, now: now)
        XCTAssertNil(state.pendingConfirmation)
        XCTAssertNil(state.draft?.recordID)

        apply(.vehicleSelected(F.vehicleB), to: &state, now: now)
        XCTAssertNil(state.pendingConfirmation)
        XCTAssertNil(state.draft)
        XCTAssertEqual(state.selectedVehicleID, F.vehicleB)
    }

    /// 編集中に車両一覧更新で編集中車両が削除された場合、安全に編集を終了することを検証します。
    ///
    /// 責務: 他画面での車両削除に伴う孤立ドラフト残留防止を確認します。
    func testUpdateVehiclesFinishesEditingWhenDraftVehicleIsRemoved() {
        let now = F.date(2025, 6, 1)
        let recordA = F.record(vehicle: F.vehicleA, at: F.date(2025, 5, 1), items: [F.item(F.oil)])
        var state = makeState(records: [recordA])
        apply(.editRequested(recordA.id), to: &state, now: now)
        XCTAssertNotNil(state.draft)

        let remainingVehicle = VehicleProfile(id: F.vehicleB, vin: "V2", name: "B")
        MaintenanceListTransitions.updateVehicles([remainingVehicle], in: &state)

        XCTAssertNil(state.draft)
        XCTAssertNil(state.editingSessionID)
        XCTAssertEqual(state.phase, .idle)
        XCTAssertEqual(state.selectedVehicleID, F.vehicleB)
    }

    /// 未変更時の `.editingCancelled` 即時終了、削除・取り下げ確認、および対象外アクションが `false` を返すことを検証します。
    ///
    /// 責務: `MaintenanceConfirmationTransitions` の全分岐（未変更キャンセル・削除確認・取り下げ・未処理返却）を確認します。
    func testUnchangedEditingCancelledDeleteDismissAndUnhandledActions() {
        let now = F.date(2025, 6, 1)
        let recordA = F.record(vehicle: F.vehicleA, at: F.date(2025, 5, 1), items: [F.item(F.oil)])
        var state = makeState(records: [recordA])

        apply(.editRequested(recordA.id), to: &state, now: now)
        XCTAssertTrue(MaintenanceConfirmationTransitions.apply(.editingCancelled, to: &state))
        XCTAssertNil(state.draft)
        XCTAssertEqual(state.phase, .idle)

        XCTAssertNil(MaintenanceConfirmationTransitions.takeAccepted(from: &state))
        XCTAssertTrue(MaintenanceConfirmationTransitions.apply(.deleteRequested(recordA.id), to: &state))
        XCTAssertEqual(state.pendingConfirmation, .delete(recordA.id))
        XCTAssertTrue(MaintenanceConfirmationTransitions.apply(.confirmationDismissed, to: &state))
        XCTAssertNil(state.pendingConfirmation)
        XCTAssertFalse(MaintenanceConfirmationTransitions.apply(.refreshRequested, to: &state))
    }

    private func makeState(records: [MaintenanceRecord]) -> MaintenanceState {
        var state = MaintenanceState()
        state.vehicles = [
            VehicleProfile(id: F.vehicleA, vin: "V1", name: "A"),
            VehicleProfile(id: F.vehicleB, vin: "V2", name: "B")
        ]
        state.selectedVehicleID = F.vehicleA
        state.records = records
        state.catalog = F.catalog()
        return state
    }

    private func apply(_ action: MaintenanceAction, to state: inout MaintenanceState, now: Date) {
        if MaintenanceListTransitions.apply(action, to: &state) { return }
        if MaintenanceDraftTransitions.apply(action, to: &state, now: now) { return }
        _ = MaintenanceConfirmationTransitions.apply(action, to: &state)
    }
}
