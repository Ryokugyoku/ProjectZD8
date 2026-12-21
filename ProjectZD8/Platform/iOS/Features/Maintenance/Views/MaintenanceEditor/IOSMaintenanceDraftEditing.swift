#if os(iOS)
import SwiftUI
import ZD8Domain

/// 入力中の記録を読み書きする Binding を作ります。変更は `draftChanged` として送ります。
struct IOSMaintenanceDraftEditing {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 画面操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 記録の1項目を読み書きする Binding です。
    ///
    /// 責務: 項目の変更を、変更後の入力全体を送る操作へ変換します。
    /// - Parameter keyPath: 入力の書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    func binding<Value>(_ keyPath: WritableKeyPath<MaintenanceEditorDraft, Value>) -> Binding<Value> {
        Binding(
            get: { draft[keyPath: keyPath] },
            set: { value in
                var changed = draft
                changed[keyPath: keyPath] = value
                send(.draftChanged(changed))
            }
        )
    }

    /// 写真の説明を読み書きする Binding です。
    ///
    /// 責務: 指定した写真の説明の変更を、入力全体を送る操作へ変換します。
    /// - Parameter photoID: 写真 ID。
    /// - Returns: 説明欄へ渡す Binding。
    func captionBinding(photoID: UUID) -> Binding<String> {
        Binding(
            get: { draft.photos.first { $0.id == photoID }?.caption ?? "" },
            set: { caption in
                guard let index = draft.photos.firstIndex(where: { $0.id == photoID }) else { return }
                var changed = draft
                changed.photos[index].caption = caption
                send(.draftChanged(changed))
            }
        )
    }

    /// 傷の記録の1項目を読み書きする Binding です。
    ///
    /// 責務: 傷の記録がない入力でも既定の値を返し、書き込みは傷の記録ごと入力全体を送る操作へ変換します。
    /// - Parameter keyPath: 傷の記録の書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    func damageBinding<Value>(_ keyPath: WritableKeyPath<MaintenanceDamageReport, Value>) -> Binding<Value> {
        Binding(
            get: { (draft.damage ?? MaintenanceDamageReport())[keyPath: keyPath] },
            set: { value in
                var report = draft.damage ?? MaintenanceDamageReport()
                report[keyPath: keyPath] = value
                var changed = draft
                changed.damage = report
                send(.draftChanged(changed))
            }
        )
    }

    /// 締結グループの1項目を読み書きする Binding です。
    ///
    /// 責務: 項目の変更を、変更後のグループを送る操作へ変換します。
    /// - Parameters:
    ///   - group: 入力中のグループ。
    ///   - keyPath: グループの書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    func fastenerBinding<Value>(
        _ group: MaintenanceFastenerGroup,
        _ keyPath: WritableKeyPath<MaintenanceFastenerGroup, Value>
    ) -> Binding<Value> {
        Binding(
            get: { group[keyPath: keyPath] },
            set: { value in
                var changed = group
                changed[keyPath: keyPath] = value
                send(.fastenerGroupChanged(changed))
            }
        )
    }

    /// 図で押された場所を、傷の場所へ入れる・外す操作として送ります。
    ///
    /// 責務: `MaintenanceDamageEditing.toggled` の結果を入力全体として送ります。
    /// - Parameter location: 押された場所。
    func toggleDamageLocation(_ location: MaintenanceDamageLocation) {
        var changed = draft
        changed.damage = MaintenanceDamageEditing.toggled(draft.damage ?? MaintenanceDamageReport(), location: location)
        send(.draftChanged(changed))
    }
}
#endif
