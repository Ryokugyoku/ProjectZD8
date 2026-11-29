#if os(macOS)
import SwiftUI

/// 傷の記録の入力欄(写真・車の図・種類・状態・詳細)を順に並べます。
struct MacOSMaintenanceEditorDamageSections: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 修理の記録として選べる記録です。
    let repairRecords: [MaintenanceRecord]
    /// 見出しに使うカタログです。
    let catalog: MaintenanceCatalog
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 傷の入力の区画を並べます。
    ///
    /// 責務: 写真 → 図 → 種類 → 状態 → 詳細の順に配置します。
    var body: some View {
        let editing = MacOSMaintenanceDamageDraftEditing(draft: draft, send: send)
        MacOSMaintenanceEditorPhotosSection(draft: draft, send: send, metrics: metrics)
        MacOSMaintenanceEditorDamageDiagramSection(editing: editing, metrics: metrics)
        MacOSMaintenanceEditorDamageKindSection(editing: editing, metrics: metrics)
        MacOSMaintenanceEditorDamageStatusSection(editing: editing, metrics: metrics)
        MacOSMaintenanceEditorDamageDetailsSection(
            editing: editing,
            repairRecords: repairRecords,
            catalog: catalog,
            metrics: metrics
        )
    }
}
#endif
