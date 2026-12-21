import Foundation
import ZD8Domain

/// 車両の選択、絞り込み、走行距離、部品別履歴に関する状態遷移です。
enum MaintenanceListTransitions {
    /// 一覧スコープに関わる操作を状態へ反映します。
    ///
    /// 責務: 車両選択、記録選択、走行距離、領域絞り込み、部品別履歴の操作を状態更新へ変換します。
    /// - Parameters:
    ///   - action: 通知された操作。
    ///   - state: 更新する状態。
    /// - Returns: この操作群で処理した場合は true。
    static func apply(_ action: MaintenanceAction, to state: inout MaintenanceState) -> Bool {
        switch action {
        case let .vehicleSelected(id): selectVehicle(id, in: &state)
        case let .recordSelected(id): state.selectedRecordID = id
        case let .odometerReadingsChanged(readings): state.odometerReadings = readings
        case let .areaFilterChanged(areaID): state.areaFilter = areaID
        case let .partHistoryRequested(partID): state.historyPartID = partID
        default: return false
        }
        return true
    }

    /// Garage 由来の登録車両集合を整備対象選択へ反映します。
    ///
    /// 責務: 現在の車両集合を保持し、編集中車両が削除された場合は編集を安全に終了し、無効な選択だけを先頭車両へ修正します。
    /// - Parameters:
    ///   - vehicles: 現在のアカウントに属する登録車両。
    ///   - state: 更新する状態。
    static func updateVehicles(_ vehicles: [VehicleProfile], in state: inout MaintenanceState) {
        state.vehicles = vehicles
        if let draftVehicleID = state.draft?.vehicleID,
           !vehicles.contains(where: { $0.id == draftVehicleID }) {
            MaintenanceDraftTransitions.finishEditing(in: &state)
        }
        if let selected = state.selectedVehicleID, vehicles.contains(where: { $0.id == selected }) {
            return
        }
        state.selectedVehicleID = vehicles.first?.id
        state.selectedRecordID = nil
    }

    /// 表示する車両を切り替えます。未保存の変更がある場合は破棄確認へ誘導します。
    ///
    /// 責務: 同一車両選択を無視し、別車両への切替時に未保存編集が即時消失しないよう保護します。
    private static func selectVehicle(_ id: VehicleID, in state: inout MaintenanceState) {
        guard id != state.selectedVehicleID else { return }
        if let draft = state.draft {
            if draft.hasUnsavedChanges {
                state.pendingConfirmation = .discardChanges(next: .selectVehicle(id))
                return
            }
            MaintenanceDraftTransitions.finishEditing(in: &state)
        }
        state.selectedVehicleID = id
        state.selectedRecordID = nil
    }
}
