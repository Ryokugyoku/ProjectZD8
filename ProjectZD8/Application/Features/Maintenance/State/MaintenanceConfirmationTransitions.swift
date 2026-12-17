import Foundation

/// 取り消しと削除の確認に関する状態遷移です。
enum MaintenanceConfirmationTransitions {
    /// 確認の要求と取り消しを状態へ反映します。
    ///
    /// 責務: 取り消し・削除の要求を確認待ちへ変え、確認の取り下げを反映します。
    /// - Parameters:
    ///   - action: 通知された操作。
    ///   - state: 更新する状態。
    /// - Returns: この操作群で処理した場合は true。
    static func apply(_ action: MaintenanceAction, to state: inout MaintenanceState) -> Bool {
        switch action {
        case .editingCancelled: requestCancel(&state)
        case let .deleteRequested(id): state.pendingConfirmation = .delete(id)
        case .confirmationDismissed: state.pendingConfirmation = nil
        default: return false
        }
        return true
    }

    /// 入力の取り消しを要求します。
    ///
    /// 責務: 未保存の変更があれば保留遷移付きで確認を出し、なければすぐ閉じます。
    private static func requestCancel(_ state: inout MaintenanceState) {
        if state.draft?.hasUnsavedChanges == true {
            state.pendingConfirmation = .discardChanges(next: .close)
        } else {
            MaintenanceDraftTransitions.finishEditing(in: &state)
        }
    }

    /// 確認待ちを取り出して消します。
    ///
    /// 責務: 承認された確認を1件返し、確認待ちを空にします。
    /// - Parameter state: 更新する状態。
    /// - Returns: 実行すべき確認。なければ nil。
    static func takeAccepted(from state: inout MaintenanceState) -> MaintenancePendingConfirmation? {
        defer { state.pendingConfirmation = nil }
        return state.pendingConfirmation
    }

    /// 承認された未保存破棄後の保留遷移を実行し、編集モードを離脱したかを返します。
    ///
    /// 責務: 現在の編集内容を破棄して次の画面遷移（終了・車両切替・別記録編集・新規作成）を実行します。
    /// - Parameters:
    ///   - next: 破棄後に実行する保留遷移。
    ///   - state: 更新する状態。
    ///   - now: 新規作成開始時の現在日時。
    /// - Returns: 編集を終了して一覧へ戻った場合は `true`、別の編集へ継続した場合は `false`。
    static func applyDiscardTransition(
        _ next: MaintenancePendingEditorTransition,
        to state: inout MaintenanceState,
        now: Date
    ) -> Bool {
        MaintenanceDraftTransitions.finishEditing(in: &state)
        switch next {
        case .close:
            return true
        case let .selectVehicle(vehicleID):
            state.selectedVehicleID = vehicleID
            state.selectedRecordID = nil
            return true
        case let .edit(recordID):
            _ = MaintenanceDraftTransitions.apply(.editRequested(recordID), to: &state, now: now)
            return state.draft == nil
        case let .create(request):
            _ = MaintenanceDraftTransitions.apply(.createRequested(request), to: &state, now: now)
            return state.draft == nil
        }
    }
}
