#if os(iOS)
import ZD8Domain

/// iOS AppShell における PID 設定シートの表示排他・起動ガード・探索連携を判定する純粋ロジックです。
///
/// 履歴セッション詳細およびガレージの双方から単一のシート提示経路を制御し、
/// 他モーダルとの表示競合、削除中状態の表示、親シート消滅時の探索シート残留を防ぎます。
enum IOSPIDSettingsSheetPresentationPolicy {
    /// 独自 PID 探索画面へ引き渡す車両コンテキストの解決結果です。
    struct ExplorerVehicleContext: Equatable {
        /// 探索対象として選択された車両 ID です。
        let vehicleID: VehicleID?
        /// 車両プロフィールまたは車両別特別設定から解決した型式コードです。
        let modelCode: String?
    }

    /// 履歴詳細等の外部導線から PID 設定シートを開いてよいかを返します。
    ///
    /// 責務: アカウント削除中や他モーダル表示中、および対象車両不在の状態で PID 設定要求を発火させない起動ガードを提供します。
    /// - Parameters:
    ///   - vehicleID: PID 設定を開く対象の車両 ID。
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    ///   - isSettingsPresented: 設定シートが表示中かどうか。
    ///   - isVehicleEditorPresented: 車両登録・編集モーダルが表示中かどうか。
    ///   - isVehicleUnknownAssignmentPresented: 車両不明ログ紐付けシートが表示中かどうか。
    ///   - isAutomaticRecordingChoicePresented: 記録開始方法の選択シートが表示中かどうか。
    /// - Returns: PID 設定要求を送出してよい場合は `true`。
    static func shouldOpenFromSessionDetail(
        vehicleID: VehicleID,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase,
        isSettingsPresented: Bool = false,
        isVehicleEditorPresented: Bool = false,
        isVehicleUnknownAssignmentPresented: Bool = false,
        isAutomaticRecordingChoicePresented: Bool = false
    ) -> Bool {
        canPresent(
            vehicleID: vehicleID,
            vehicles: vehicles,
            accountDeletionPhase: accountDeletionPhase,
            isSettingsPresented: isSettingsPresented,
            isVehicleEditorPresented: isVehicleEditorPresented,
            isVehicleUnknownAssignmentPresented: isVehicleUnknownAssignmentPresented,
            isAutomaticRecordingChoicePresented: isAutomaticRecordingChoicePresented
        )
    }

    /// AppShell ルートで PID 設定シートを表示状態にすべきかを返します。
    ///
    /// 責務: 設定対象車両が登録済みであり、アカウント削除中や他モーダルと競合しないときだけ `true` を返します。
    /// - Parameters:
    ///   - pidSettingsVehicleID: 車両管理状態が保持する PID 設定対象車両 ID。
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    ///   - isSettingsPresented: 設定シートが表示中かどうか。
    ///   - isVehicleEditorPresented: 車両登録・編集モーダルが表示中かどうか。
    ///   - isVehicleUnknownAssignmentPresented: 車両不明ログ紐付けシートが表示中かどうか。
    ///   - isAutomaticRecordingChoicePresented: 記録開始方法の選択シートが表示中かどうか。
    /// - Returns: PID 設定シートを表示すべき場合は `true`。
    static func isSheetPresented(
        pidSettingsVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase,
        isSettingsPresented: Bool = false,
        isVehicleEditorPresented: Bool = false,
        isVehicleUnknownAssignmentPresented: Bool = false,
        isAutomaticRecordingChoicePresented: Bool = false
    ) -> Bool {
        guard let pidSettingsVehicleID else { return false }
        return canPresent(
            vehicleID: pidSettingsVehicleID,
            vehicles: vehicles,
            accountDeletionPhase: accountDeletionPhase,
            isSettingsPresented: isSettingsPresented,
            isVehicleEditorPresented: isVehicleEditorPresented,
            isVehicleUnknownAssignmentPresented: isVehicleUnknownAssignmentPresented,
            isAutomaticRecordingChoicePresented: isAutomaticRecordingChoicePresented
        )
    }

    /// 親の PID 設定シート閉鎖やアカウント削除に連動して独自 PID 探索シートを閉じるべきかを返します。
    ///
    /// 責務: `pidSettingsVehicleID` が `nil` に戻った場合またはアカウント削除中に探索シートの残留を防ぎます。
    /// - Parameters:
    ///   - pidSettingsVehicleID: 現在の PID 設定対象車両 ID。
    ///   - accountDeletionPhase: 現在のアカウント削除進行段階。
    /// - Returns: 探索シートを閉じるべき場合は `true`。
    static func shouldDismissPIDExplorer(
        pidSettingsVehicleID: VehicleID?,
        accountDeletionPhase: AccountDeletionPhase = .idle
    ) -> Bool {
        pidSettingsVehicleID == nil || accountDeletionPhase != .idle
    }

    /// 独自 PID 探索画面へ引き渡す車両 ID と型式コードを解決します。
    ///
    /// 責務: `VehicleConnectionMatchingPolicy` による車両プロフィールの型式解決を優先し、未設定時は車両別特別設定辞書へフォールバックします。
    /// - Parameters:
    ///   - pidSettingsVehicleID: PID 設定シートの対象車両 ID。
    ///   - vehicles: 現在の登録済み車両一覧。
    ///   - specialPIDModelCodeByVehicleID: 車両 ID ごとの特別 PID 型式コード辞書。
    /// - Returns: 探索画面へ通知する車両コンテキスト。
    static func explorerVehicleContext(
        pidSettingsVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        specialPIDModelCodeByVehicleID: [VehicleID: String]
    ) -> ExplorerVehicleContext {
        let vehicle = pidSettingsVehicleID.flatMap { id in
            vehicles.first(where: { $0.id == id })
        }
        let modelCode = VehicleConnectionMatchingPolicy().vehicleModelCode(vehicle: vehicle)
            ?? pidSettingsVehicleID.flatMap { specialPIDModelCodeByVehicleID[$0] }
        return ExplorerVehicleContext(vehicleID: pidSettingsVehicleID, modelCode: modelCode)
    }

    /// 指定車両の PID 設定シートを安全に起動・表示できる共通条件を判定します。
    ///
    /// 責務: アカウント削除段階、他モーダルの表示状態、対象車両の実在を単一ロジックで検証します。
    private static func canPresent(
        vehicleID: VehicleID,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase,
        isSettingsPresented: Bool,
        isVehicleEditorPresented: Bool,
        isVehicleUnknownAssignmentPresented: Bool,
        isAutomaticRecordingChoicePresented: Bool
    ) -> Bool {
        guard accountDeletionPhase == .idle else { return false }
        let hasCompetingModal = isSettingsPresented
            || isVehicleEditorPresented
            || isVehicleUnknownAssignmentPresented
            || isAutomaticRecordingChoicePresented
        guard !hasCompetingModal else { return false }
        return vehicles.contains(where: { $0.id == vehicleID })
    }
}
#endif
