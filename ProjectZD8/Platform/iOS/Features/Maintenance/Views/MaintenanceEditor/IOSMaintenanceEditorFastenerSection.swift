#if os(iOS)
import SwiftUI

/// 重整備のネジ記録(部位ごとの本数・段階締め・組立時のチェックリスト)のセクションです。
struct IOSMaintenanceEditorFastenerSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 部位ごとのカードと、部位の追加のボタンを描画します。
    ///
    /// 責務: 部位ごとの入力と、部位の追加を並べます。
    var body: some View {
        Section("maintenance.section.fasteners") {
            Text("maintenance.fastener.guidance").font(.caption).foregroundStyle(.secondary)
            ForEach(editing.draft.fastenerGroups) { group in
                IOSMaintenanceEditorFastenerGroupView(group: group, editing: editing)
            }
            Button("maintenance.add.fastener_group", systemImage: "plus") { editing.send(.fastenerGroupAdded) }
        }
    }
}
#endif
