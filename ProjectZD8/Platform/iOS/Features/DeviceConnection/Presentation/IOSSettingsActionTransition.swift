#if os(iOS)
import ZD8Domain

/// iOS設定画面の操作に基づく表示状態の純粋な状態遷移と副作用要求を組み立てます。
enum IOSSettingsActionTransition {
    /// 設定画面から受け取った操作を状態へ適用し、後続で実行すべき副作用列を返します。
    ///
    /// 責務: 1件のiOS設定操作を純粋な状態更新と副作用一覧へ変換します。
    /// - Parameters:
    ///   - action: 設定画面から通知された型付き操作。
    ///   - state: 更新対象の設定画面表示状態。
    /// - Returns: 状態更新後に実行すべき副作用の配列。
    static func apply(_ action: IOSSettingsAction, to state: inout IOSSettingsState) -> [IOSSettingsActionEffect] {
        if let effects = applyAdapterSelectionAction(action, to: &state) {
            return effects
        }
        return applySettingsPresentationAction(action, to: &state)
    }

    /// アダプター候補の探索と選択・詳細確認に関する操作を状態へ適用します。
    ///
    /// 責務: アダプター選択フローの操作を処理した場合は副作用列を返し、対象外操作は `nil` を返します。
    /// - Parameters:
    ///   - action: 設定画面から通知された型付き操作。
    ///   - state: 更新対象の設定画面表示状態。
    /// - Returns: 選択フローを処理した場合は副作用列、対象外の場合は `nil`。
    private static func applyAdapterSelectionAction(
        _ action: IOSSettingsAction,
        to state: inout IOSSettingsState
    ) -> [IOSSettingsActionEffect]? {
        switch action {
        case let .adapterSelectionRequested(slot):
            state.presentedAdapterSlot = slot
            return [.startBluetoothDiscovery]
        case .bluetoothRefreshRequested:
            return [.startBluetoothDiscovery]
        case let .adapterCandidateSelected(adapter):
            state.inspectedAdapter = adapter
            state.hasAdapterAssignmentConflict = false
            return []
        case .inspectedAdapterConfirmed:
            return confirmInspectedAdapter(in: &state)
        case .inspectedAdapterDeclined, .adapterDetailsDismissed:
            dismissInspectedAdapterDetails(in: &state)
            return []
        case .adapterSelectionCancelled:
            return closeAdapterSelection(in: &state)
        default:
            return nil
        }
    }

    /// 設定シート開閉・注目誘導・再照合に関する操作を状態へ適用します。
    ///
    /// 責務: 設定シートの提示起点管理と表示中更新の操作を状態へ反映し、必要な副作用列を返します。
    /// - Parameters:
    ///   - action: 設定画面から通知された型付き操作。
    ///   - state: 更新対象の設定画面表示状態。
    /// - Returns: 状態更新後に実行すべき副作用の配列。
    private static func applySettingsPresentationAction(
        _ action: IOSSettingsAction,
        to state: inout IOSSettingsState
    ) -> [IOSSettingsActionEffect] {
        switch action {
        case let .settingsOpened(origin):
            state.isSettingsPresented = true
            state.settingsPresentationOrigin = origin
            if origin == .homeAdapterSetup {
                state.adapterAttentionSequence &+= 1
            }
            return []
        case .settingsDismissed:
            state.isSettingsPresented = false
            state.settingsPresentationOrigin = nil
            if state.presentedAdapterSlot != nil || state.inspectedAdapter != nil {
                return closeAdapterSelection(in: &state)
            }
            return []
        case .adapterAttentionRequested:
            state.adapterAttentionSequence &+= 1
            return []
        case let .adapterAttentionConsumed(sequence):
            consumeAdapterAttention(sequence, in: &state)
            return []
        case .settingsAppeared:
            return [.refreshPreference]
        default:
            return []
        }
    }

    /// 詳細確認中のBluetooth候補を現在のスロットへ確定し、必要な保存・探索中止効果を返します。
    ///
    /// 責務: 役割重複の検証後にアダプター割当を確定し、選択シートの状態を閉じて副作用列を返します。
    /// - Parameter state: 更新対象の設定画面表示状態。
    /// - Returns: プライマリー保存（該当時）および探索中止の副作用列。
    private static func confirmInspectedAdapter(in state: inout IOSSettingsState) -> [IOSSettingsActionEffect] {
        guard let adapter = state.inspectedAdapter,
              let slot = state.presentedAdapterSlot else { return [] }
        guard AdapterAssignmentPolicy.conflictingRole(
            for: adapter,
            assigningTo: slot,
            assignments: state.selectedAdapters
        ) == nil else {
            state.hasAdapterAssignmentConflict = true
            return []
        }
        state.selectedAdapters[slot] = adapter
        var effects: [IOSSettingsActionEffect] = []
        if slot == .primary {
            effects.append(.savePrimaryPreference(adapter))
        }
        effects.append(contentsOf: closeAdapterSelection(in: &state))
        if slot == .primary, state.settingsPresentationOrigin == .homeAdapterSetup {
            state.isSettingsPresented = false
            state.settingsPresentationOrigin = nil
        }
        return effects
    }

    /// Bluetooth候補選択の一時状態を閉じ、探索中止の副作用を返します。
    ///
    /// 責務: アダプター選択に伴う一時表示状態を閉じて探索中止要求を返します。
    /// - Parameter state: 更新対象の設定画面表示状態。
    /// - Returns: 探索中止を表す副作用配列。
    private static func closeAdapterSelection(in state: inout IOSSettingsState) -> [IOSSettingsActionEffect] {
        state.inspectedAdapter = nil
        state.hasAdapterAssignmentConflict = false
        state.presentedAdapterSlot = nil
        return [.cancelDiscovery]
    }

    /// 接続情報の詳細表示だけを閉じ、候補一覧と探索状態を維持します。
    ///
    /// 責務: 詳細シート閉鎖時に選択候補と役割競合フラグだけを解除して候補一覧へ戻します。
    /// - Parameter state: 更新対象の設定画面表示状態。
    private static func dismissInspectedAdapterDetails(in state: inout IOSSettingsState) {
        state.inspectedAdapter = nil
        state.hasAdapterAssignmentConflict = false
    }

    /// 未消費の注目要求番号が現在の要求と一致する場合に限り消費済みとして記録します。
    ///
    /// 責務: 一致した注目要求番号だけを消費済みへ進め、重複アニメーションを抑止します。
    /// - Parameters:
    ///   - sequence: 画面が処理完了した注目要求番号。
    ///   - state: 更新対象の設定画面表示状態。
    private static func consumeAdapterAttention(_ sequence: UInt, in state: inout IOSSettingsState) {
        guard sequence == state.adapterAttentionSequence else { return }
        state.consumedAdapterAttentionSequence = sequence
    }
}
#endif
