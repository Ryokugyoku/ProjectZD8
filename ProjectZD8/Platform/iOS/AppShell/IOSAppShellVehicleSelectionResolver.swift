#if os(iOS)
import Foundation
import ZD8Domain

/// iOS AppShell 全体で共有する選択車両 ID を解決する純粋ヘルパーです。
enum IOSAppShellVehicleSelectionResolver {
    /// 現在の選択車両・登録車両一覧・接続中車両・アカウント削除段階から有効な選択車両 ID を解決します。
    ///
    /// 責務: アカウント削除中は選択をクリアし、通常時は既存選択維持→接続中→既定車両→先頭車両の順で解決します。
    /// - Parameters:
    ///   - currentSelectedVehicleID: AppShell が現在保持している選択車両 ID。
    ///   - vehicles: 現在のアカウントに属する登録車両一覧。
    ///   - activeConnectionVehicleID: 進行中セッションに紐づく車両 ID。
    ///   - accountDeletionPhase: アカウント削除の現在段階。
    /// - Returns: 正規化された選択車両 ID。対象なしまたはアカウント削除中は `nil`。
    static func resolveSelectedVehicleID(
        currentSelectedVehicleID: VehicleID?,
        vehicles: [VehicleProfile],
        activeConnectionVehicleID: VehicleID?,
        accountDeletionPhase: AccountDeletionPhase
    ) -> VehicleID? {
        guard accountDeletionPhase == .idle, !vehicles.isEmpty else {
            return nil
        }
        let validIDs = Set(vehicles.map(\.id))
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
}
#endif
