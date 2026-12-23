import Foundation
import ZD8Domain

/// `AnalysisWorkspaceModel` と AppShell 間の車両選択同期を担当します。
extension AnalysisWorkspaceModel {
    /// AppShell の選択車両 ID を `AnalysisWorkspaceModel` へ重複・無限ループなく同期します。
    ///
    /// 責務: 選択変更・未読込・明示再表示時のみ `.vehicleSelected` を送信し、進行中読込や不要な再読込を防ぎます。
    /// - Parameters:
    ///   - vehicleID: 同期対象の車両 ID。
    ///   - refreshIfLoaded: 同一車両が読込済みの場合にバックグラウンド再読込を要求するかどうか。
    func syncVehicleSelection(_ vehicleID: VehicleID?, refreshIfLoaded: Bool) {
        guard let vehicleID else {
            if state.selectedVehicleID != nil || state.phase != .idle {
                send(.vehicleSelected(nil))
            }
            return
        }
        guard state.selectedVehicleID == vehicleID else {
            send(.vehicleSelected(vehicleID))
            return
        }
        guard shouldTriggerReloadForSameVehicle(refreshIfLoaded: refreshIfLoaded) else { return }
        send(.vehicleSelected(vehicleID))
    }

    /// 同一車両選択状態で再送信（初期読込または再読込）が必要かを判定します。
    ///
    /// 責務: 読込中重複を抑止しつつ、サインイン済み未読込時または明示リフレッシュ要求時のみ再実行を許可します。
    /// - Parameter refreshIfLoaded: 読込済みでも再読込を行うかどうか。
    /// - Returns: `.vehicleSelected` を送信すべき場合は `true`。
    private func shouldTriggerReloadForSameVehicle(refreshIfLoaded: Bool) -> Bool {
        guard state.phase != .loading, !state.isRefreshing else { return false }
        switch state.phase {
        case .idle, .failed:
            return accountIdentifier != nil
        case .loaded:
            return refreshIfLoaded
        case .loading:
            return false
        }
    }
}
