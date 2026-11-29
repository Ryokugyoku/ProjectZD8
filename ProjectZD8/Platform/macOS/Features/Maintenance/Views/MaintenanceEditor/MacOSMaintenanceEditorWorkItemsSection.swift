#if os(macOS)
import SwiftUI

/// 明細(部品と作業)のカードを並べ、追加の操作を持つ区画です。
struct MacOSMaintenanceEditorWorkItemsSection: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 部品・項目の定義です。
    let catalog: MaintenanceCatalog
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 部品選択の吹き出しを表示するかを示します。
    @State private var showsPartPicker = false

    /// 明細のカードと追加ボタンを並べます。
    ///
    /// 責務: カードの変更・削除を `workItemChanged`・`workItemRemoved` へ接続します。
    var body: some View {
        GroupBox("maintenance.section.work_items") {
            VStack(spacing: 14 * metrics.scale) {
                ForEach(draft.workItems) { item in
                    MacOSMaintenanceEditorWorkItemCard(
                        item: item,
                        photos: draft.photos,
                        catalog: catalog,
                        metrics: metrics,
                        onChange: { send(.workItemChanged($0)) },
                        onRemove: { send(.workItemRemoved(item.id)) }
                    )
                }
                addButtons
            }
            .padding(12 * metrics.scale)
        }
    }

    /// 領域から部品を選んで足すボタンと、自由記録で足すボタンです。
    private var addButtons: some View {
        HStack {
            Button("maintenance.add.work_item", systemImage: "plus") { showsPartPicker = true }
                .popover(isPresented: $showsPartPicker, arrowEdge: .bottom) {
                    MacOSMaintenancePartSelector(catalog: catalog, metrics: metrics) { partID, workType in
                        send(.workItemAdded(partID, workType))
                        showsPartPicker = false
                    }
                    .padding(12 * metrics.scale)
                    .frame(width: 320 * metrics.scale)
                }
            Button("maintenance.entry.freeform", systemImage: "square.and.pencil") { send(.workItemAdded(nil, .partReplacement)) }
            Spacer()
        }
    }
}
#endif
