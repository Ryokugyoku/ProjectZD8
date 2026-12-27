#if os(iOS)
import ZD8Domain

/// 車両不明ログ紐付けシートと車両登録フルスクリーンモーダル間の逐次遷移を判定する純粋ロジックです。
///
/// SwiftUI では同一ルート上の `.sheet` と `.fullScreenCover` の同時表示で Presentation 競合が起きるため、
/// 閉鎖完了イベントごとの遷移可否とスワイプ閉じガードをこの型へ集約します。
enum IOSVehicleUnknownAssignmentSheetTransition {
    /// 紐付けシートが閉じた直後に車両登録モーダルを起動すべきかを返します。
    ///
    /// 責務: 車両登録への一時退避による閉鎖時のみ `true` を返し、通常の閉じる操作では登録を起動しないようにします。
    /// - Parameter registrationFlowPhase: 現在の車両登録遷移フェーズ。
    /// - Returns: 手動新規登録を開始すべき場合は `true`。
    static func onAssignmentSheetDismiss(
        registrationFlowPhase: VehicleUnknownSessionAssignmentState.VehicleRegistrationFlowPhase
    ) -> Bool {
        registrationFlowPhase == .suspendingSheetForRegistration
    }

    /// 車両登録モーダル起動試行の結果に応じた紐付けモデルへの通知アクションを返します。
    ///
    /// 責務: モーダルが表示状態になれば待機フェーズへ進め、開始拒否された場合は即座に紐付けシートへ復帰させます。
    /// - Parameters:
    ///   - isEditorPresented: 車両登録・編集モーダルが実際に表示状態になったかどうか。
    ///   - vehicles: 現在の登録済み車両一覧。
    /// - Returns: `VehicleUnknownSessionModel` へ送出するアクション。
    static func resolveEditorStart(
        isEditorPresented: Bool,
        vehicles: [VehicleProfile]
    ) -> VehicleUnknownSessionAction {
        if isEditorPresented {
            return .vehicleRegistrationPresentationStarted
        }
        return .vehicleRegistrationFinished(vehicles: vehicles)
    }

    /// 車両登録・編集モーダルが閉じた時に紐付け画面へ完了復帰を通知すべきかを返します。
    ///
    /// 責務: 紐付け画面からの登録完了待機中のときだけ `true` を返し、ガレージ等からの通常登録終了では発火しないようにします。
    /// - Parameter registrationFlowPhase: 現在の車両登録遷移フェーズ。
    /// - Returns: 紐付け画面へ復帰通知を送るべき場合は `true`。
    static func onVehicleEditorDismiss(
        registrationFlowPhase: VehicleUnknownSessionAssignmentState.VehicleRegistrationFlowPhase
    ) -> Bool {
        registrationFlowPhase == .awaitingRegistrationCompletion
    }

    /// 紐付けシートの `Binding.set` でユーザーによる通常の閉じる操作として扱うべきかを返します。
    ///
    /// 責務: `isPresented` が `false` かつ通常状態（`.idle`）のときだけ `true` を返し、登録退避中の選択状態消去を防ぎます。
    /// - Parameters:
    ///   - isPresented: Binding へ書き込まれた表示フラグ。
    ///   - registrationFlowPhase: 現在の車両登録遷移フェーズ。
    /// - Returns: `.assignmentDismissed` を送出すべき場合は `true`。
    static func shouldDismissAssignmentInteractively(
        isPresented: Bool,
        registrationFlowPhase: VehicleUnknownSessionAssignmentState.VehicleRegistrationFlowPhase
    ) -> Bool {
        !isPresented && registrationFlowPhase == .idle
    }
}
#endif
