#if os(iOS)
/// iOS の車両登録・編集モーダル表示可否・破棄抑止・キャンセル分岐を決める純粋ロジックです。
enum IOSVehicleEditorPresentation {
    /// キャンセル操作に対する遷移方針です。
    enum CancelDecision: Equatable {
        /// 保存処理中のため操作を無視します。
        case ignored
        /// 未保存変更の破棄確認アラートを表示します。
        case showDiscardAlert
        /// 確認なしで新規登録を即座に終了します。
        case dismissRegistration
        /// 確認なしで既存車両の編集を即座に終了します。
        case dismissEdit

        /// 即座に終了する場合に送出すべき車両管理アクションを返します（終了しない場合は `nil`）。
        ///
        /// 責務: キャンセル遷移方針を `VehicleEditorDiscardConfirmation.cancelAction` と整合したアクションへ変換します。
        var immediateAction: VehicleManagementAction? {
            switch self {
            case .ignored, .showDiscardAlert:
                return nil
            case .dismissRegistration:
                return VehicleEditorDiscardConfirmation.cancelAction(isRegistration: true)
            case .dismissEdit:
                return VehicleEditorDiscardConfirmation.cancelAction(isRegistration: false)
            }
        }
    }

    /// 車両登録・編集のフルスクリーンモーダルを表示すべきかを返します。
    ///
    /// 責務: `editingVehicle` が存在し、かつ `.registering` または `.editing` 段階のときのみ `true` を返します。
    /// - Parameter state: 現在の車両管理状態。
    /// - Returns: モーダルを表示すべき場合は `true`。
    static func isPresented(state: VehicleManagementState) -> Bool {
        guard state.editingVehicle != nil else { return false }
        return state.phase == .registering || state.phase == .editing
    }

    /// システムジェスチャによるモーダル閉じ操作を抑止すべきかを返します。
    ///
    /// 責務: 未保存変更があるか保存処理中の場合に `true` を返し、誤破棄や処理中断を防ぎます。
    /// - Parameters:
    ///   - hasUnsavedChanges: 編集ドラフトに未保存変更があるかどうか。
    ///   - isSaving: 保存処理が進行中かどうか。
    /// - Returns: 閉じる操作を抑止すべき場合は `true`。
    static func isInteractiveDismissDisabled(hasUnsavedChanges: Bool, isSaving: Bool) -> Bool {
        hasUnsavedChanges || isSaving
    }

    /// キャンセル操作時の振る舞いを決定します。
    ///
    /// 責務: 保存中は無視し、未保存変更があれば確認アラート、なければ種別に応じた終了方針を返します。
    /// - Parameters:
    ///   - hasUnsavedChanges: 編集ドラフトに未保存変更があるかどうか。
    ///   - isSaving: 保存処理が進行中かどうか。
    ///   - isRegistration: 新規登録フローかどうか。
    /// - Returns: キャンセル操作の分岐結果。
    static func decideCancelAction(
        hasUnsavedChanges: Bool,
        isSaving: Bool,
        isRegistration: Bool
    ) -> CancelDecision {
        guard !isSaving else { return .ignored }
        if VehicleEditorDiscardConfirmation.shouldConfirmDiscard(
            hasUnsavedChanges: hasUnsavedChanges,
            isSaving: isSaving
        ) {
            return .showDiscardAlert
        }
        return isRegistration ? .dismissRegistration : .dismissEdit
    }
}
#endif
