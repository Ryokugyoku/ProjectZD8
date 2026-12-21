#if os(macOS)
import Foundation
import ZD8Domain

/// macOS Garage 内で表示できる階層遷移先です。
enum MacOSGarageRoute: Hashable {
    /// 指定車両のコンディション・性能総括画面です。
    case vehicleCondition(VehicleID)
}

/// macOS Garage の階層ナビゲーション遷移経路を管理します。
struct MacOSGarageNavigationState: Equatable {
    /// ルート画面から現在画面までの遷移先です。
    var path: [MacOSGarageRoute] = []

    /// 指定車両のコンディション・性能総括画面へ遷移します。
    ///
    /// 責務: 同一ルートが連続で積まれないよう確認した上で総括画面を追加します。
    /// - Parameter vehicleID: 総括対象の登録車両識別子。
    mutating func openVehicleCondition(for vehicleID: VehicleID) {
        let route = MacOSGarageRoute.vehicleCondition(vehicleID)
        guard path.last != route else { return }
        path.append(route)
    }

    /// 最新の車両集合と表示段階に基づき、無効になった遷移先を安全にポップします。
    ///
    /// 責務: 車両削除や編集・識別確認画面への移行時に総括画面を取り除き、`.dismissed` 送出対象の車両識別子を返します。
    /// - Parameters:
    ///   - availableVehicleIDs: 現在存在する登録車両識別子の集合。
    ///   - dismissesAllRoutes: 識別確認・編集画面への切替により総括経路を閉じるかどうか。
    /// - Returns: ポップによって閉じた総括画面の対象車両識別子。ポップ不要時は `nil`。
    @discardableResult
    mutating func reconcile(
        availableVehicleIDs: Set<VehicleID>,
        dismissesAllRoutes: Bool = false
    ) -> VehicleID? {
        if dismissesAllRoutes {
            return popAllConditionRoutes()
        }
        guard let invalidIndex = path.firstIndex(where: { !isValid($0, availableVehicleIDs: availableVehicleIDs) }) else {
            return nil
        }
        let removed = path[invalidIndex...]
        path.removeSubrange(invalidIndex...)
        return firstVehicleConditionID(in: removed)
    }

    /// 単一遷移先が現在の登録車両一覧で有効かを判定します。
    ///
    /// 責務: 対象車両が現在の車両一覧に存在するかを検証します。
    /// - Parameters:
    ///   - route: 判定対象のルート。
    ///   - availableVehicleIDs: 現在存在する車両識別子集合。
    /// - Returns: 有効な場合は `true`。
    private func isValid(_ route: MacOSGarageRoute, availableVehicleIDs: Set<VehicleID>) -> Bool {
        switch route {
        case let .vehicleCondition(vehicleID):
            availableVehicleIDs.contains(vehicleID)
        }
    }

    /// 全遷移経路を取り除き、含まれていた総括対象車両識別子を返します。
    ///
    /// 責務: 全画面モード移行時にスタックを空へ戻し、後処理対象を通知します。
    /// - Returns: 最初に見つかった総括対象車両識別子。
    private mutating func popAllConditionRoutes() -> VehicleID? {
        let targetID = firstVehicleConditionID(in: path[...])
        path.removeAll()
        return targetID
    }

    /// 取り除かれた遷移経路スライスから最初に見つかった総括対象車両識別子を返します。
    ///
    /// 責務: 削除対象となった車両コンディション画面の識別子を抽出します。
    /// - Parameter routes: 削除されたルート群。
    /// - Returns: 最初に見つかった車両識別子。
    private func firstVehicleConditionID(in routes: ArraySlice<MacOSGarageRoute>) -> VehicleID? {
        for route in routes {
            if case let .vehicleCondition(vehicleID) = route {
                return vehicleID
            }
        }
        return nil
    }
}
#endif
