#if os(macOS)
import SwiftUI
import ZD8Domain

/// 傷の記録の入力欄(写真・車の図・種類・状態・詳細)を順に並べます。
struct MacOSMaintenanceEditorDamageSections: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 写真追加・削除の差分更新トリガです。
    var photoRevision: UInt = 0
    /// 修理の記録として選べる記録です。
    let repairRecords: [MaintenanceRecord]
    /// 見出しに使うカタログです。
    let catalog: MaintenanceCatalog
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 傷の入力の区画を並べます。
    ///
    /// 責務: 写真 → 図 → 種類 → 状態 → 詳細の順に配置します。
    var body: some View {
        let editing = MacOSMaintenanceDamageDraftEditing(draft: draft, send: send)
        MacOSMaintenanceEditorPhotosSection(draft: draft, photoRevision: photoRevision, send: send)
        MacOSMaintenanceEditorDamageDiagramSection(editing: editing)
        MacOSMaintenanceEditorDamageKindSection(editing: editing)
        MacOSMaintenanceEditorDamageStatusSection(editing: editing)
        MacOSMaintenanceEditorDamageDetailsSection(
            editing: editing,
            repairRecords: repairRecords,
            catalog: catalog
        )
    }
}
#endif
