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
    /// 責務: 未保存の変更があれば確認を出し、なければすぐ閉じます。
    private static func requestCancel(_ state: inout MaintenanceState) {
        if state.draft?.hasUnsavedChanges == true {
            state.pendingConfirmation = .discardChanges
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
}
