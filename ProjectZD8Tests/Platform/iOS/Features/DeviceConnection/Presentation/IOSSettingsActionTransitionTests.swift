#if os(iOS)
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSSettingsActionTransition` の純粋状態遷移と副作用要求列を検証します。
@MainActor
final class IOSSettingsActionTransitionTests: XCTestCase {
    /// スロット指定の選択開始で `presentedAdapterSlot` 更新と探索開始副作用が返ることを検証します。
    ///
    /// 責務: プライマリー・セカンダリー双方の選択開始操作が対象スロット設定と探索開始を要求することを確認します。
    func testAdapterSelectionRequestedSetsSlotAndStartsDiscovery() {
        var state = IOSSettingsState()

        let primaryEffects = IOSSettingsActionTransition.apply(.adapterSelectionRequested(.primary), to: &state)
        XCTAssertEqual(state.presentedAdapterSlot, .primary)
        XCTAssertEqual(primaryEffects, [.startBluetoothDiscovery])

        let secondaryEffects = IOSSettingsActionTransition.apply(.adapterSelectionRequested(.secondary), to: &state)
        XCTAssertEqual(state.presentedAdapterSlot, .secondary)
        XCTAssertEqual(secondaryEffects, [.startBluetoothDiscovery])
    }

    /// 再探索操作が既存の選択状態を保持したまま探索開始副作用だけを返すことを検証します。
    ///
    /// 責務: `.bluetoothRefreshRequested` が他の状態項目を破壊せず再探索だけを発火することを確認します。
    func testBluetoothRefreshRequestedPreservesStateAndStartsDiscovery() {
        let existing = makeAdapter(id: "existing", name: "Existing")
        var state = IOSSettingsState()
        state.presentedAdapterSlot = .primary
        state.selectedAdapters[.primary] = existing

        let effects = IOSSettingsActionTransition.apply(.bluetoothRefreshRequested, to: &state)

        XCTAssertEqual(effects, [.startBluetoothDiscovery])
        XCTAssertEqual(state.presentedAdapterSlot, .primary)
        XCTAssertEqual(state.selectedAdapters[.primary], existing)
    }

    /// 候補選択操作で詳細対象を更新し、既存の役割競合フラグを解除することを検証します。
    ///
    /// 責務: 別候補を選び直した際に前回の競合警告が持ち越されないことを確認します。
    func testAdapterCandidateSelectedUpdatesInspectedAndClearsConflict() {
        let candidate = makeAdapter(id: "candidate", name: "Candidate")
        var state = IOSSettingsState()
        state.hasAdapterAssignmentConflict = true

        let effects = IOSSettingsActionTransition.apply(.adapterCandidateSelected(candidate), to: &state)

        XCTAssertEqual(effects, [])
        XCTAssertEqual(state.inspectedAdapter, candidate)
        XCTAssertFalse(state.hasAdapterAssignmentConflict)
    }

    /// 手動起点の設定シートではプライマリー確定後も設定シートを開いたまま維持し、保存と探索中止を返すことを検証します。
    ///
    /// 責務: `.manual` 起点でのプライマリー確定時の副作用順序とシート維持を確認します。
    func testInspectedAdapterConfirmedPrimaryManualKeepsSettingsOpen() {
        let primary = makeAdapter(id: "primary", name: "Primary")
        var state = IOSSettingsState()
        state.isSettingsPresented = true
        state.settingsPresentationOrigin = .manual
        state.presentedAdapterSlot = .primary
        state.inspectedAdapter = primary
        state.hasAdapterAssignmentConflict = true

        let effects = IOSSettingsActionTransition.apply(.inspectedAdapterConfirmed, to: &state)

        XCTAssertEqual(effects, [.savePrimaryPreference(primary), .cancelDiscovery])
        XCTAssertEqual(state.selectedAdapters[.primary], primary)
        XCTAssertNil(state.presentedAdapterSlot)
        XCTAssertNil(state.inspectedAdapter)
        XCTAssertFalse(state.hasAdapterAssignmentConflict)
        XCTAssertTrue(state.isSettingsPresented)
        XCTAssertEqual(state.settingsPresentationOrigin, .manual)
    }

    /// ホーム起点の設定シートではプライマリー確定時に設定シートも自動で閉じ、同一スロット再割当を許容することを検証します。
    ///
    /// 責務: `.homeAdapterSetup` 起点での自動閉鎖と同一役割への再選択許容を確認します。
    func testInspectedAdapterConfirmedPrimaryHomeOriginClosesSettings() {
        let primary = makeAdapter(id: "primary", name: "Primary")
        var state = IOSSettingsState()
        state.isSettingsPresented = true
        state.settingsPresentationOrigin = .homeAdapterSetup
        state.selectedAdapters[.primary] = primary
        state.presentedAdapterSlot = .primary
        state.inspectedAdapter = primary

        let effects = IOSSettingsActionTransition.apply(.inspectedAdapterConfirmed, to: &state)

        XCTAssertEqual(effects, [.savePrimaryPreference(primary), .cancelDiscovery])
        XCTAssertEqual(state.selectedAdapters[.primary], primary)
        XCTAssertNil(state.presentedAdapterSlot)
        XCTAssertNil(state.inspectedAdapter)
        XCTAssertFalse(state.isSettingsPresented)
        XCTAssertNil(state.settingsPresentationOrigin)
    }

    /// セカンダリー確定時はホーム起点でも設定シートを維持し、既定設定保存を発行しないことを検証します。
    ///
    /// 責務: `.secondary` スロット確定が探索中止だけを要求しプライマリー保存を行わないことを確認します。
    func testInspectedAdapterConfirmedSecondaryKeepsSettingsOpenAndSkipsSave() {
        let primary = makeAdapter(id: "primary", name: "Primary")
        let secondary = makeAdapter(id: "secondary", name: "Secondary")
        var state = IOSSettingsState()
        state.isSettingsPresented = true
        state.settingsPresentationOrigin = .homeAdapterSetup
        state.selectedAdapters[.primary] = primary
        state.presentedAdapterSlot = .secondary
        state.inspectedAdapter = secondary

        let effects = IOSSettingsActionTransition.apply(.inspectedAdapterConfirmed, to: &state)

        XCTAssertEqual(effects, [.cancelDiscovery])
        XCTAssertEqual(state.selectedAdapters[.primary], primary)
        XCTAssertEqual(state.selectedAdapters[.secondary], secondary)
        XCTAssertNil(state.presentedAdapterSlot)
        XCTAssertNil(state.inspectedAdapter)
        XCTAssertTrue(state.isSettingsPresented)
        XCTAssertEqual(state.settingsPresentationOrigin, .homeAdapterSetup)
    }

    /// 確定対象・スロット欠落および別役割重複時に状態を変更せず（競合時はフラグのみ立て）副作用なしを返すことを検証します。
    ///
    /// 責務: 無効な確定操作や役割重複エラーで不正な割当・保存・シート閉鎖が起きないことを確認します。
    func testInspectedAdapterConfirmedGuardsMissingSelectionAndRoleConflict() {
        let shared = makeAdapter(id: "shared", name: "Shared")

        var missingInspectedState = IOSSettingsState()
        missingInspectedState.presentedAdapterSlot = .primary
        XCTAssertEqual(IOSSettingsActionTransition.apply(.inspectedAdapterConfirmed, to: &missingInspectedState), [])
        XCTAssertEqual(missingInspectedState.presentedAdapterSlot, .primary)
        XCTAssertNil(missingInspectedState.selectedAdapters[.primary])

        var missingSlotState = IOSSettingsState()
        missingSlotState.inspectedAdapter = shared
        XCTAssertEqual(IOSSettingsActionTransition.apply(.inspectedAdapterConfirmed, to: &missingSlotState), [])
        XCTAssertEqual(missingSlotState.inspectedAdapter, shared)
        XCTAssertNil(missingSlotState.selectedAdapters[.primary])

        var conflictState = IOSSettingsState()
        conflictState.isSettingsPresented = true
        conflictState.settingsPresentationOrigin = .homeAdapterSetup
        conflictState.selectedAdapters[.secondary] = shared
        conflictState.presentedAdapterSlot = .primary
        conflictState.inspectedAdapter = shared

        let conflictEffects = IOSSettingsActionTransition.apply(.inspectedAdapterConfirmed, to: &conflictState)

        XCTAssertEqual(conflictEffects, [])
        XCTAssertTrue(conflictState.hasAdapterAssignmentConflict)
        XCTAssertNil(conflictState.selectedAdapters[.primary])
        XCTAssertEqual(conflictState.presentedAdapterSlot, .primary)
        XCTAssertEqual(conflictState.inspectedAdapter, shared)
        XCTAssertTrue(conflictState.isSettingsPresented)
        XCTAssertEqual(conflictState.settingsPresentationOrigin, .homeAdapterSetup)

        var reverseConflictState = IOSSettingsState()
        reverseConflictState.isSettingsPresented = true
        reverseConflictState.settingsPresentationOrigin = .homeAdapterSetup
        reverseConflictState.selectedAdapters[.primary] = shared
        reverseConflictState.presentedAdapterSlot = .secondary
        reverseConflictState.inspectedAdapter = shared

        let reverseConflictEffects = IOSSettingsActionTransition.apply(.inspectedAdapterConfirmed, to: &reverseConflictState)

        XCTAssertEqual(reverseConflictEffects, [])
        XCTAssertTrue(reverseConflictState.hasAdapterAssignmentConflict)
        XCTAssertEqual(reverseConflictState.selectedAdapters[.primary], shared)
        XCTAssertNil(reverseConflictState.selectedAdapters[.secondary])
        XCTAssertEqual(reverseConflictState.presentedAdapterSlot, .secondary)
        XCTAssertEqual(reverseConflictState.inspectedAdapter, shared)
        XCTAssertTrue(reverseConflictState.isSettingsPresented)
        XCTAssertEqual(reverseConflictState.settingsPresentationOrigin, .homeAdapterSetup)
    }

    /// 詳細却下および詳細閉鎖が選択スロットと既存割当を残し、詳細対象と競合フラグだけを消すことを検証します。
    ///
    /// 責務: `.inspectedAdapterDeclined` と `.adapterDetailsDismissed` が一覧選択状態を維持することを確認します。
    func testInspectedAdapterDeclinedAndDetailsDismissedClearOnlyDetails() {
        let existing = makeAdapter(id: "existing", name: "Existing")
        let candidate = makeAdapter(id: "candidate", name: "Candidate")

        for action in [IOSSettingsAction.inspectedAdapterDeclined, .adapterDetailsDismissed] {
            var state = IOSSettingsState()
            state.selectedAdapters[.primary] = existing
            state.presentedAdapterSlot = .primary
            state.inspectedAdapter = candidate
            state.hasAdapterAssignmentConflict = true

            let effects = IOSSettingsActionTransition.apply(action, to: &state)

            XCTAssertEqual(effects, [])
            XCTAssertEqual(state.selectedAdapters[.primary], existing)
            XCTAssertEqual(state.presentedAdapterSlot, .primary)
            XCTAssertNil(state.inspectedAdapter)
            XCTAssertFalse(state.hasAdapterAssignmentConflict)
        }
    }

    /// 選択キャンセルが一時選択状態を消去し探索中止を返しつつ、設定シートと既存割当を保持することを検証します。
    ///
    /// 責務: `.adapterSelectionCancelled` の状態リセット範囲と副作用を確認します。
    func testAdapterSelectionCancelledClearsSelectionAndCancelsDiscovery() {
        let existing = makeAdapter(id: "existing", name: "Existing")
        let candidate = makeAdapter(id: "candidate", name: "Candidate")
        var state = IOSSettingsState()
        state.isSettingsPresented = true
        state.settingsPresentationOrigin = .manual
        state.selectedAdapters[.primary] = existing
        state.presentedAdapterSlot = .primary
        state.inspectedAdapter = candidate
        state.hasAdapterAssignmentConflict = true

        let effects = IOSSettingsActionTransition.apply(.adapterSelectionCancelled, to: &state)

        XCTAssertEqual(effects, [.cancelDiscovery])
        XCTAssertEqual(state.selectedAdapters[.primary], existing)
        XCTAssertTrue(state.isSettingsPresented)
        XCTAssertEqual(state.settingsPresentationOrigin, .manual)
        XCTAssertNil(state.presentedAdapterSlot)
        XCTAssertNil(state.inspectedAdapter)
        XCTAssertFalse(state.hasAdapterAssignmentConflict)
    }

    /// 設定シート起動が起点を記録し、ホーム起動時のみ注目要求番号をオーバーフロー許容で加算することを検証します。
    ///
    /// 責務: `.settingsOpened` の起点別挙動と `UInt.max` 境界のラップアラウンドを確認します。
    func testSettingsOpenedManagesOriginAndAttentionSequence() {
        var state = IOSSettingsState()

        XCTAssertEqual(IOSSettingsActionTransition.apply(.settingsOpened(.manual), to: &state), [])
        XCTAssertTrue(state.isSettingsPresented)
        XCTAssertEqual(state.settingsPresentationOrigin, .manual)
        XCTAssertEqual(state.adapterAttentionSequence, 0)

        XCTAssertEqual(IOSSettingsActionTransition.apply(.settingsOpened(.homeAdapterSetup), to: &state), [])
        XCTAssertTrue(state.isSettingsPresented)
        XCTAssertEqual(state.settingsPresentationOrigin, .homeAdapterSetup)
        XCTAssertEqual(state.adapterAttentionSequence, 1)

        state.adapterAttentionSequence = .max
        XCTAssertEqual(IOSSettingsActionTransition.apply(.settingsOpened(.homeAdapterSetup), to: &state), [])
        XCTAssertEqual(state.adapterAttentionSequence, 0)
    }

    /// 設定シート閉鎖で提示状態を閉じ、選択中または詳細表示中のみ探索中止を発行することを検証します。
    ///
    /// 責務: `.settingsDismissed` 時の選択状態クリーンアップ有無と探索中止条件を確認します。
    func testSettingsDismissedClearsPresentationAndCancelsOnlyWhenSelecting() {
        var idleState = IOSSettingsState()
        idleState.isSettingsPresented = true
        idleState.settingsPresentationOrigin = .manual
        XCTAssertEqual(IOSSettingsActionTransition.apply(.settingsDismissed, to: &idleState), [])
        XCTAssertFalse(idleState.isSettingsPresented)
        XCTAssertNil(idleState.settingsPresentationOrigin)

        var slotSelectingState = IOSSettingsState()
        slotSelectingState.isSettingsPresented = true
        slotSelectingState.settingsPresentationOrigin = .homeAdapterSetup
        slotSelectingState.presentedAdapterSlot = .primary
        slotSelectingState.hasAdapterAssignmentConflict = true
        XCTAssertEqual(IOSSettingsActionTransition.apply(.settingsDismissed, to: &slotSelectingState), [.cancelDiscovery])
        XCTAssertFalse(slotSelectingState.isSettingsPresented)
        XCTAssertNil(slotSelectingState.settingsPresentationOrigin)
        XCTAssertNil(slotSelectingState.presentedAdapterSlot)
        XCTAssertFalse(slotSelectingState.hasAdapterAssignmentConflict)

        var inspectedOnlyState = IOSSettingsState()
        inspectedOnlyState.isSettingsPresented = true
        inspectedOnlyState.inspectedAdapter = makeAdapter(id: "candidate", name: "Candidate")
        XCTAssertEqual(IOSSettingsActionTransition.apply(.settingsDismissed, to: &inspectedOnlyState), [.cancelDiscovery])
        XCTAssertFalse(inspectedOnlyState.isSettingsPresented)
        XCTAssertNil(inspectedOnlyState.inspectedAdapter)
    }

    /// 注目要求番号の加算と一致時のみ消費される境界動作を検証します。
    ///
    /// 責務: 古い要求番号の消費拒否、一致番号の消費確定、`UInt.max` 加算の安全性を確認します。
    func testAdapterAttentionRequestedAndConsumedBoundary() {
        var state = IOSSettingsState()

        XCTAssertEqual(IOSSettingsActionTransition.apply(.adapterAttentionRequested, to: &state), [])
        XCTAssertEqual(state.adapterAttentionSequence, 1)
        XCTAssertTrue(state.hasPendingAdapterAttention)

        XCTAssertEqual(IOSSettingsActionTransition.apply(.adapterAttentionConsumed(0), to: &state), [])
        XCTAssertEqual(state.consumedAdapterAttentionSequence, 0)
        XCTAssertTrue(state.hasPendingAdapterAttention)

        XCTAssertEqual(IOSSettingsActionTransition.apply(.adapterAttentionConsumed(1), to: &state), [])
        XCTAssertEqual(state.consumedAdapterAttentionSequence, 1)
        XCTAssertFalse(state.hasPendingAdapterAttention)

        state.adapterAttentionSequence = .max
        XCTAssertEqual(IOSSettingsActionTransition.apply(.adapterAttentionRequested, to: &state), [])
        XCTAssertEqual(state.adapterAttentionSequence, 0)
    }

    /// 設定画面表示イベントが状態を変更せず軽量再照合の副作用を返すことを検証します。
    ///
    /// 責務: `.settingsAppeared` が `.refreshPreference` のみを要求することを確認します。
    func testSettingsAppearedRequestsPreferenceRefresh() {
        var state = IOSSettingsState()
        let expectedState = state

        let effects = IOSSettingsActionTransition.apply(.settingsAppeared, to: &state)

        XCTAssertEqual(effects, [.refreshPreference])
        XCTAssertEqual(state, expectedState)
    }

    /// テスト用の `DiscoveredAdapter` を生成します。
    ///
    /// 責務: 状態遷移検証で用いるBluetoothアダプター候補を構築します。
    private func makeAdapter(id: String, name: String) -> DiscoveredAdapter {
        DiscoveredAdapter(
            id: id,
            transportMode: .bluetooth,
            displayName: name,
            systemIdentifier: id,
            isConnected: false
        )
    }
}
#endif
