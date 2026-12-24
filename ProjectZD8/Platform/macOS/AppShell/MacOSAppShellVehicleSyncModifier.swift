#if os(macOS)
import SwiftUI
import ZD8Domain

/// 車両・接続・Maintenance・画面遷移の変化を監視して選択同期トリガーを発火するモディファイアです。
struct MacOSAppShellVehicleSyncModifier: ViewModifier {
    /// 登録済み車両一覧です。
    let vehicles: [VehicleProfile]
    /// アクティブ接続セッションの車両 ID です。
    let activeConnectionVehicleID: VehicleID?
    /// アカウント削除段階です。
    let accountDeletionPhase: AccountDeletionPhase
    /// 現在のサイドバー遷移先です。
    let selectedDestination: MacOSSidebarDestination
    /// Maintenance の現在状態です。
    let maintenanceState: MaintenanceState
    /// 初回表示時の再解決コールバックです。
    let onAppearSync: () -> Void
    /// 車両一覧変化時の再解決コールバックです。
    let onVehiclesChange: () -> Void
    /// 接続車両変化時の再解決コールバックです。
    let onConnectionVehicleChange: (VehicleID?) -> Void
    /// アカウント削除段階変化時の再解決コールバックです。
    let onAccountDeletionChange: () -> Void
    /// Maintenance 選択変化時の逆同期コールバックです。
    let onMaintenanceSelectedVehicleChange: (VehicleID?, VehicleID?) -> Void
    /// Maintenance 編集完了や画面復帰時の再同期コールバックです。
    let onMaintenanceSyncOpportunity: () -> Void

    /// 各種状態変化の監視モディファイアを接続します。
    ///
    /// 責務: 選択状態の再解決と Maintenance との双方向同期トリガーを単一箇所へ集約します。
    /// - Parameter content: 監視対象のシェルビュー。
    /// - Returns: 状態同期モディファイアを付与したビュー。
    func body(content: Content) -> some View {
        content
            .onAppear(perform: onAppearSync)
            .onChange(of: vehicles) { _, _ in onVehiclesChange() }
            .onChange(of: activeConnectionVehicleID) { _, newValue in onConnectionVehicleChange(newValue) }
            .onChange(of: accountDeletionPhase) { _, _ in onAccountDeletionChange() }
            .onChange(of: maintenanceState.selectedVehicleID) { oldValue, newValue in
                onMaintenanceSelectedVehicleChange(oldValue, newValue)
            }
            .onChange(of: maintenanceState.vehicles) { _, _ in onMaintenanceSyncOpportunity() }
            .onChange(of: selectedDestination) { _, destination in
                if destination == .maintenance {
                    onMaintenanceSyncOpportunity()
                }
            }
            .onChange(of: maintenanceState.draft == nil) { _, isNil in
                if isNil { onMaintenanceSyncOpportunity() }
            }
            .onChange(of: maintenanceState.phase) { _, phase in
                if phase != .saving { onMaintenanceSyncOpportunity() }
            }
            .onChange(of: maintenanceState.pendingConfirmation == nil) { _, isNil in
                if isNil { onMaintenanceSyncOpportunity() }
            }
    }
}
#endif
