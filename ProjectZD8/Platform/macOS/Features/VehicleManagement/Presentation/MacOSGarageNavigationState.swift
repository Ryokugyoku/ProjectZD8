#if os(macOS)
import Foundation
import ZD8Domain

/// macOS Garage 内で表示できる階層遷移先です（旧 `.vehicleCondition` はトップレベル解析タブへ移行済みです）。
enum MacOSGarageRoute: Hashable {}

/// macOS Garage の階層ナビゲーション遷移経路を管理します。
struct MacOSGarageNavigationState: Equatable {
    /// ルート画面から現在画面までの遷移先です。
    var path: [MacOSGarageRoute] = []

    /// 最新の車両集合と表示段階に基づき、無効になった遷移先を安全にポップします。
    ///
    /// 責務: 車両管理状態の変化や編集移行時に不要な遷移スタックが残らないよう空経路へ整理します。
    /// - Parameters:
    ///   - availableVehicleIDs: 現在存在する登録車両識別子の集合。
    ///   - dismissesAllRoutes: 識別確認・編集画面への切替により経路を閉じるかどうか。
    /// - Returns: 互換用戻り値。旧総括ルート廃止後は常に `nil`。
    @discardableResult
    mutating func reconcile(
        availableVehicleIDs _: Set<VehicleID>,
        dismissesAllRoutes _: Bool = false
    ) -> VehicleID? {
        path.removeAll()
        return nil
    }
}
#endif
