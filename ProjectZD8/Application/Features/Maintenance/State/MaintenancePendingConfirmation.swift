import Foundation
import ZD8Domain

/// 未保存の編集内容を破棄した後に実行する保留中の遷移先です。
nonisolated enum MaintenancePendingEditorTransition: Equatable, Sendable {
    /// エディタを閉じて一覧へ戻ります。
    case close
    /// 指定した整備記録の編集へ切り替えます。
    case edit(MaintenanceRecordID)
    /// 指定した入口から新規整備入力を開始します。
    case create(MaintenanceEntryRequest)
    /// 指定した車両へ一覧表示を切り替えます。
    case selectVehicle(VehicleID)
}

/// ユーザーの確認を待っている操作です。
nonisolated enum MaintenancePendingConfirmation: Equatable, Sendable {
    /// 未保存の入力を破棄し、保留中の遷移を実行します。
    case discardChanges(next: MaintenancePendingEditorTransition)
    /// 指定の記録を削除します。
    case delete(MaintenanceRecordID)

    /// 確認の見出しのローカライズキーです。
    var titleKey: String {
        switch self {
        case .discardChanges: "maintenance.confirm.discard.title"
        case .delete: "maintenance.confirm.delete.title"
        }
    }

    /// 確認の説明のローカライズキーです。
    var messageKey: String {
        switch self {
        case .discardChanges: "maintenance.confirm.discard.message"
        case .delete: "maintenance.confirm.delete.message"
        }
    }

    /// 実行する側のボタンのローカライズキーです。
    var actionKey: String {
        switch self {
        case .discardChanges: "maintenance.confirm.discard.action"
        case .delete: "maintenance.confirm.delete.action"
        }
    }

    /// 取りやめる側のボタンのローカライズキーです。
    var dismissKey: String {
        switch self {
        case .discardChanges: "maintenance.confirm.discard.cancel"
        case .delete: "maintenance.confirm.delete.cancel"
        }
    }
}
