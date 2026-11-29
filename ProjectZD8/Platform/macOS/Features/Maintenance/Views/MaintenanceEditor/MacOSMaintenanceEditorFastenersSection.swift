#if os(macOS)
import SwiftUI

/// オーバーホールの分解本数と締結トルクを記録する区画です。作り直しは別段階で、中身は従来のUIを移したものです。
struct MacOSMaintenanceEditorFastenersSection: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 案内、締結グループ、追加ボタンを並べます。
    ///
    /// 責務: グループの変更・削除・本数の追加を Action へ接続します。
    var body: some View {
        GroupBox("maintenance.section.fasteners") {
            VStack(alignment: .leading, spacing: 14 * metrics.scale) {
                Text("maintenance.fastener.guidance").font(.caption).foregroundStyle(.secondary)
                ForEach(draft.fastenerGroups) { group in
                    MacOSMaintenanceEditorFastenerGroupCard(
                        group: group,
                        hasPhotos: !draft.photos.isEmpty,
                        metrics: metrics,
                        onChange: replace,
                        send: send
                    )
                }
                Button("maintenance.add.fastener_group", systemImage: "plus") { send(.fastenerGroupAdded) }
            }
            .padding(12 * metrics.scale)
        }
    }

    /// 同じIDの締結グループを置き換えて入力へ反映します。
    private func replace(_ group: MaintenanceFastenerGroup) {
        var changed = draft
        changed.fastenerGroups = draft.fastenerGroups.map { $0.id == group.id ? group : $0 }
        send(.draftChanged(changed))
    }
}
#endif
