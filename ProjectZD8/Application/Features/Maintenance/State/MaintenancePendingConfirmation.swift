import Foundation

/// ユーザーの確認を待っている操作です。
nonisolated enum MaintenancePendingConfirmation: Equatable, Sendable {
    /// 未保存の入力を破棄します。
    case discardChanges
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
