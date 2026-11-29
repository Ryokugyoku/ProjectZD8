#if os(iOS)
import SwiftUI

/// 重整備の締結記録(分解・締結の証跡)のセクションです。作り直しは後の段階で行うため、従来の入力をそのまま移しています。
struct IOSMaintenanceEditorFastenerSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 締結グループの一覧と、追加のボタンを描画します。
    ///
    /// 責務: 締結グループごとの入力と、グループの追加を並べます。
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
