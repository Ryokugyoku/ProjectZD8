import Foundation

/// 車両の選択、絞り込み、走行距離、部品別履歴に関する状態遷移です。
enum MaintenanceListTransitions {
    /// 一覧スコープに関わる操作を状態へ反映します。
    ///
    /// 責務: 車両選択、走行距離、領域絞り込み、部品別履歴の操作を状態更新へ変換します。
    /// - Parameters:
    ///   - action: 通知された操作。
    ///   - state: 更新する状態。
    /// - Returns: この操作群で処理した場合は true。
    static func apply(_ action: MaintenanceAction, to state: inout MaintenanceState) -> Bool {
        switch action {
        case let .vehicleSelected(id): state.selectedVehicleID = id
        case let .odometerReadingsChanged(readings): state.odometerReadings = readings
        case let .areaFilterChanged(areaID): state.areaFilter = areaID
        case let .partHistoryRequested(partID): state.historyPartID = partID
        default: return false
        }
        return true
    }

    /// Garage由来の登録車両集合を整備対象選択へ反映します。
    ///
    /// 責務: 現在の車両集合を保持し、無効な選択だけを先頭車両へ修正します。
    /// - Parameters:
    ///   - vehicles: 現在のアカウントに属する登録車両。
    ///   - state: 更新する状態。
    static func updateVehicles(_ vehicles: [VehicleProfile], in state: inout MaintenanceState) {
        state.vehicles = vehicles
        if let selected = state.selectedVehicleID, vehicles.contains(where: { $0.id == selected }) {
            return
        }
        state.selectedVehicleID = vehicles.first?.id
    }
}
