import Foundation
import ZD8Domain

/// iPhone の接続履歴タブにおける階層遷移先を表します。
enum IOSConnectionHistoryRoute: Hashable, Sendable {
    /// 指定車両グループの絞り込み可能なセッション一覧画面です。
    case vehicleSessions(ConnectionHistoryVehicleGroupID)
    /// 指定セッションの詳細画面です。
    case sessionDetail(ConnectionSessionID)
    /// 指定車両のコンディション・性能総括画面です。
    case vehicleCondition(VehicleID)
}

/// iPhone の接続履歴タブにおける `NavigationStack` 遷移経路を管理します。
struct IOSConnectionHistoryNavigationState: Equatable, Sendable {
    /// 現在のナビゲーションパスです。
    var path: [IOSConnectionHistoryRoute] = []

    /// 現在の遷移経路に含まれる車両コンディション・性能総括の対象車両識別子です。
    var activeVehicleConditionID: VehicleID? {
        for route in path {
            if case let .vehicleCondition(vehicleID) = route {
                return vehicleID
            }
        }
        return nil
    }

    /// 指定車両のコンディション・性能総括画面を重複なく遷移経路へ追加します。
    ///
    /// 責務: 同一ルートが末尾に連続追加されないよう制御して総括画面へ遷移します。
    /// - Parameter vehicleID: 総括対象の登録車両識別子。
    mutating func openVehicleCondition(for vehicleID: VehicleID) {
        let route = IOSConnectionHistoryRoute.vehicleCondition(vehicleID)
        guard path.last != route else { return }
        path.append(route)
    }

    /// 最新のセッション集合と車両グループ集合に基づき、無効になった遷移先を安全にポップします。
    ///
    /// 責務: 削除されたセッション詳細や空になった車両グループ画面から取り残されないよう、最初に無効となった経路位置以降を取り除きます。
    /// - Parameters:
    ///   - availableSessionIDs: 現在存在する接続セッションIDの集合。
    ///   - availableGroupIDs: 現在存在する車両グループIDの集合。
    mutating func reconcile(
        availableSessionIDs: Set<ConnectionSessionID>,
        availableGroupIDs: Set<ConnectionHistoryVehicleGroupID>
    ) {
        if let invalidIndex = path.firstIndex(
            where: { !isValid($0, availableSessionIDs: availableSessionIDs, availableGroupIDs: availableGroupIDs) }
        ) {
            path.removeSubrange(invalidIndex...)
        }
    }

    /// 単一ルートが現在の履歴状態で有効かを判定します。
    ///
    /// 責務: 車両一覧ルートとセッション詳細ルートが、それぞれ有効なグループまたはセッションを指しているか確認します。
    /// - Parameters:
    ///   - route: 判定対象のルート。
    ///   - availableSessionIDs: 現在存在するセッションID集合。
    ///   - availableGroupIDs: 現在存在する車両グループID集合。
    /// - Returns: 遷移先が存在する場合は `true`。
    private func isValid(
        _ route: IOSConnectionHistoryRoute,
        availableSessionIDs: Set<ConnectionSessionID>,
        availableGroupIDs: Set<ConnectionHistoryVehicleGroupID>
    ) -> Bool {
        switch route {
        case let .vehicleSessions(groupID):
            availableGroupIDs.contains(groupID)
        case let .sessionDetail(sessionID):
            availableSessionIDs.contains(sessionID)
        case let .vehicleCondition(vehicleID):
            availableGroupIDs.contains(.registered(vehicleID))
        }
    }
}
