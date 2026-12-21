#if os(macOS)
import SwiftUI
import ZD8Domain

/// 傷の記録の入力を読み書きする Binding を作ります。変更は `draftChanged` として送ります。
struct MacOSMaintenanceDamageDraftEditing {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 傷の記録です。入力にまだなければ既定の値を返します。
    var report: MaintenanceDamageReport {
        draft.damage ?? MaintenanceDamageReport()
    }

    /// 記録の1項目を読み書きする Binding です。
    ///
    /// 責務: 項目の変更を、変更後の入力全体を送る操作へ変換します。
    /// - Parameter keyPath: 入力の書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    func binding<Value>(_ keyPath: WritableKeyPath<MaintenanceEditorDraft, Value>) -> Binding<Value> {
        MacOSMaintenanceBinding.make(draft, keyPath) { send(.draftChanged($0)) }
    }

    /// 傷の記録の1項目を読み書きする Binding です。
    ///
    /// 責務: 項目の変更を、傷の記録ごと入力全体を送る操作へ変換します。
    /// - Parameter keyPath: 傷の記録の書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    func damageBinding<Value>(_ keyPath: WritableKeyPath<MaintenanceDamageReport, Value>) -> Binding<Value> {
        MacOSMaintenanceBinding.make(report, keyPath) { changedReport in
            var changed = draft
            changed.damage = changedReport
            send(.draftChanged(changed))
        }
    }

    /// 図で押された場所を、傷の場所へ入れる・外す操作として送ります。
    ///
    /// 責務: `MaintenanceDamageEditing.toggled` の結果を入力全体として送ります。
    /// - Parameter location: 押された場所。
    func toggleLocation(_ location: MaintenanceDamageLocation) {
        var changed = draft
        changed.damage = MaintenanceDamageEditing.toggled(report, location: location)
        send(.draftChanged(changed))
    }
}
#endif
