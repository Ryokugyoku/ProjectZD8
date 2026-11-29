#if os(iOS)
import SwiftUI

/// 傷の記録の入力欄(写真・車の図・種類・状態・詳細)を順に並べます。
struct IOSMaintenanceEditorDamageSections: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing
    /// 修理の記録として選べる記録です。
    let repairRecords: [MaintenanceRecord]
    /// 見出しに使うカタログです。
    let catalog: MaintenanceCatalog

    /// 傷の入力のセクションを並べます。
    ///
    /// 責務: 写真(カメラを大きく)→ 図 → 種類 → 状態 → 詳細の順に配置します。
    var body: some View {
        IOSMaintenanceEditorPhotoSection(editing: editing, isProminent: true)
        IOSMaintenanceEditorDamageDiagramSection(editing: editing)
        IOSMaintenanceEditorDamageKindSection(editing: editing)
        IOSMaintenanceEditorDamageStatusSection(editing: editing)
        IOSMaintenanceEditorDamageDetailsSection(editing: editing, repairRecords: repairRecords, catalog: catalog)
        IOSMaintenanceEditorDamageRecordSection(editing: editing)
    }
}
#endif
