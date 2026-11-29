#if os(iOS)
import SwiftUI

/// 締結グループ1件(名前・場所・本数・個別の締結)の入力です。
struct IOSMaintenanceEditorFastenerGroupView: View {
    /// 入力中の締結グループです。
    let group: MaintenanceFastenerGroup
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// グループの項目と、個別の締結証跡を並べます。
    ///
    /// 責務: 指定した締結グループの入力欄と操作を描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSMaintenanceMetrics.fieldGroupSpacing) {
            TextField("maintenance.field.fastener_group", text: binding(\.name))
            TextField("maintenance.field.location", text: binding(\.location))
            HStack {
                TextField("maintenance.field.expected_count", value: binding(\.expectedCount), format: .number)
                TextField("maintenance.field.removed_count", value: binding(\.removedCount), format: .number)
            }
            TextField("maintenance.field.removal_notes", text: binding(\.removalNotes), axis: .vertical)
            ForEach(group.installations) { evidence in
                IOSMaintenanceEditorFastenerEvidenceView(
                    groupID: group.id,
                    evidence: evidence,
                    hasPhotos: !editing.draft.photos.isEmpty,
                    editing: editing
                )
            }
            Button("maintenance.add.fastener", systemImage: "plus") { editing.send(.fastenerAdded(group.id)) }
            Button("maintenance.remove.group", role: .destructive) { editing.send(.fastenerGroupRemoved(group.id)) }
        }
        .padding(.vertical, 8)
    }

    /// 締結グループの1項目を読み書きする Binding です。
    ///
    /// 責務: 項目の変更を、変更後の入力全体を送る操作へ変換します。
    /// - Parameter keyPath: 締結グループの書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    private func binding<Value>(_ keyPath: WritableKeyPath<MaintenanceFastenerGroup, Value>) -> Binding<Value> {
        Binding(
            get: { group[keyPath: keyPath] },
            set: { value in
                guard let index = editing.draft.fastenerGroups.firstIndex(where: { $0.id == group.id }) else { return }
                var changed = editing.draft
                changed.fastenerGroups[index][keyPath: keyPath] = value
                editing.send(.draftChanged(changed))
            }
        )
    }
}
#endif
