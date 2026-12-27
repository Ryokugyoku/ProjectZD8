#if os(iOS)
import Foundation
import ZD8Domain

/// iOS AppShell 全体で共有する選択車両 ID を解決する純粋ヘルパーです。
enum IOSAppShellVehicleSelectionResolver {
    /// 現在の選択車両・登録車両一覧・接続中車両・アカウント削除段階から有効な選択車両 ID を解決します。
    ///
    /// 責務: 既存選択の維持、OBD 接続追従、接続中→既定→先頭のフォールバック、空・削除時のクリアを一貫して解決します。
    /// - Parameters:
    ///   - currentSelectedVehicleID: AppShell が現在保持している選択車両 ID。
    ///   - vehicles: 現在のアカウントに属する登録車両一覧。
    ///   - activeConnectionVehicleID: 進行中セッションに紐づく車両 ID。
    ///   - accountDeletionPhase: アカウント削除の現在段階。
    ///   - preferActiveConnection: 新しい接続車両の確定時など、接続中車両を既存選択より優先する場合は `true`。
    /// - Returns: 正規化された選択車両 ID。対象なしまたはアカウント削除中は `nil`。
    static func resolveSelectedVehicleID(
        currentSelectedVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        activeConnectionVehicleID: VehicleID?,
        accountDeletionPhase: AccountDeletionPhase,
        preferActiveConnection: Bool = false
    ) -> VehicleID? {
        guard accountDeletionPhase == .idle, !vehicles.isEmpty else {
            return nil
        }
        let validIDs = Set(vehicles.map(\.id))
        if preferActiveConnection,
           let activeConnectionVehicleID,
           validIDs.contains(activeConnectionVehicleID) {
            return activeConnectionVehicleID
        }
        if let currentSelectedVehicleID,
           validIDs.contains(currentSelectedVehicleID) {
            return currentSelectedVehicleID
        }
        if let activeConnectionVehicleID,
           validIDs.contains(activeConnectionVehicleID) {
            return activeConnectionVehicleID
        }
        return vehicles.first(where: \.isDefault)?.id ?? vehicles.first?.id
    }

    /// Maintenance へ `vehicleSelected` を送出してよい状態かを判定します。
    ///
    /// 責務: 編集中シート・保存中・未保存破棄確認アラート表示中の割り込み送出を抑制します。
    /// - Parameters:
    ///   - draftIsActive: `MaintenanceState.draft != nil` かどうか。
    ///   - isSaving: `MaintenanceState.phase == .saving` かどうか。
    ///   - hasPendingConfirmation: `MaintenanceState.pendingConfirmation != nil` かどうか。
    /// - Returns: 選択同期アクションを送出してよい場合は `true`。
    static func canSyncMaintenanceSelection(
        draftIsActive: Bool,
        isSaving: Bool,
        hasPendingConfirmation: Bool
    ) -> Bool {
        !draftIsActive && !isSaving && !hasPendingConfirmation
    }

    /// Maintenance 側の車両選択変化を AppShell 側へ逆同期すべきかを判定します。
    ///
    /// 責務: 車両一覧変更に伴う Maintenance の `vehicles.first` 自動フォールバックを無視し、有効車両間の明示切替だけを採択します。
    /// - Parameters:
    ///   - oldValue: 変更前の Maintenance 選択車両 ID。
    ///   - newValue: 変更後の Maintenance 選択車両 ID。
    ///   - currentAppShellSelection: 現在の AppShell 選択車両 ID。
    ///   - vehicles: 現在の登録車両一覧。
    ///   - accountDeletionPhase: アカウント削除段階。
    /// - Returns: AppShell 側の選択 ID を `newValue` へ更新すべき場合は `true`。
    static func shouldAdoptMaintenanceSelection(
        oldValue: VehicleID?,
        newValue: VehicleID?,
        currentAppShellSelection: VehicleID?,
        vehicles: [VehicleProfile],
        accountDeletionPhase: AccountDeletionPhase
    ) -> Bool {
        guard accountDeletionPhase == .idle else {
            return false
        }
        guard let oldValue, let newValue, oldValue != newValue else {
            return false
        }
        guard newValue != currentAppShellSelection else {
            return false
        }
        let validIDs = Set(vehicles.map(\.id))
        return validIDs.contains(oldValue) && validIDs.contains(newValue)
    }
}
#endif
