import Foundation
import ZD8Domain

/// 記録の状態と実施者を入力欄の値へ、入力欄の値を記録の値へ変換します。
nonisolated enum MaintenanceRecordEditing {
    /// 作業中かどうかを返します。
    ///
    /// 責務: 状態を作業中の切り替え値へ変換します。
    /// - Parameter status: 記録の状態。
    /// - Returns: 作業中なら true。
    static func isInProgress(_ status: MaintenanceRecordStatus) -> Bool {
        status == .inProgress
    }

    /// 作業中の切り替え値から状態を返します。
    ///
    /// 責務: 切り替え値を記録の状態へ戻します。
    /// - Parameter isInProgress: 作業中なら true。
    /// - Returns: 記録の状態。
    static func status(isInProgress: Bool) -> MaintenanceRecordStatus {
        isInProgress ? .inProgress : .completed
    }

    /// 店舗に依頼したかどうかを返します。
    ///
    /// 責務: 実施者を店舗かどうかの切り替え値へ変換します。
    /// - Parameter performer: 実施者。
    /// - Returns: 店舗なら true。
    static func isShop(_ performer: MaintenancePerformer) -> Bool {
        if case .shop = performer { return true }
        return false
    }

    /// 店名を返します。
    ///
    /// 責務: 実施者から入力欄に出す店名を取り出します。
    /// - Parameter performer: 実施者。
    /// - Returns: 店名。自分なら空文字。
    static func shopName(_ performer: MaintenancePerformer) -> String {
        if case let .shop(name) = performer { return name }
        return ""
    }

    /// 入力欄の値から実施者を作ります。
    ///
    /// 責務: 店舗なら店名を入力のまま保持し、自分なら店名を捨てます。
    /// - Parameters:
    ///   - isShop: 店舗なら true。
    ///   - shopName: 店名の入力。
    /// - Returns: 実施者。
    static func performer(isShop: Bool, shopName: String) -> MaintenancePerformer {
        isShop ? .shop(name: shopName) : .selfService
    }
}
