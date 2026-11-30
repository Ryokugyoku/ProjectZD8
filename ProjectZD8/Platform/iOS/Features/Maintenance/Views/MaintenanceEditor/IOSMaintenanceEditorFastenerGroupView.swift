#if os(iOS)
import SwiftUI

/// ネジの部位1件(名前・場所・本数・段階締め・締め付け順・チェックリスト)の入力です。
struct IOSMaintenanceEditorFastenerGroupView: View {
    /// 入力中の部位です。
    let group: MaintenanceFastenerGroup
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 部位の項目、警告、段階締め、チェックリストを並べます。
    ///
    /// 責務: 指定した部位の入力欄を並べ、本数の変更と削除を Action へ接続します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSMaintenanceMetrics.fieldGroupSpacing) {
            TextField("maintenance.field.fastener_group", text: editing.fastenerBinding(group, \.name))
            TextField("maintenance.field.location", text: editing.fastenerBinding(group, \.location))
            Stepper(value: boltCount, in: 0...MaintenanceFastenerChecklist.maximumBoltCount) {
                HStack {
                    Text("maintenance.fastener.bolt_count")
                    Spacer()
                    Text("\(boltCount.wrappedValue)").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("maintenance.field.removed_count")
                TextField("", value: editing.fastenerBinding(group, \.removedCount), format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
            }
            IOSMaintenanceEditorFastenerStepsView(group: group, editing: editing)
            TextField("maintenance.field.tightening_order", text: editing.fastenerBinding(group, \.tighteningOrder), axis: .vertical)
            TextField("maintenance.field.removal_notes", text: editing.fastenerBinding(group, \.removalNotes), axis: .vertical)
            IOSMaintenanceEditorFastenerChecklistView(group: group, photos: editing.draft.photos, editing: editing)
            Button("maintenance.remove.group", role: .destructive) { editing.send(.fastenerGroupRemoved(group.id)) }
        }
        .padding(.vertical, 8)
    }

    /// ステッパーが読み書きする本数です。変更は本数の変更として送ります。
    private var boltCount: Binding<Int> {
        Binding(
            get: { MaintenanceFastenerChecklist.boltCount(of: group) },
            set: { editing.send(.fastenerCountChanged(group.id, $0)) }
        )
    }
}
#endif
