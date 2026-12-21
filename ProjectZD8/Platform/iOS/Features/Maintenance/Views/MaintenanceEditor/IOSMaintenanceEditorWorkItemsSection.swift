#if os(iOS)
import SwiftUI
import ZD8Domain

/// 明細のセクションを並べ、明細の追加を受け付けます。
struct IOSMaintenanceEditorWorkItemsSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing
    /// 部品と項目の定義です。
    let catalog: MaintenanceCatalog
    /// 表示する入力の問題です。
    let issues: [MaintenanceDraftIssue]
    /// 明細の追加シートを表示するかを示します。
    @State private var showsAddItem = false

    /// 明細ごとのセクションと、追加のボタンを描画します。
    ///
    /// 責務: 明細の変更・削除・追加を Action として送ります。
    var body: some View {
        ForEach(editing.draft.workItems) { item in
            IOSMaintenanceEditorWorkItemSection(
                item: item,
                catalog: catalog,
                photos: editing.draft.photos,
                hasMissingPartIssue: issues.contains(.missingPart(item.id)),
                onChange: { editing.send(.workItemChanged($0)) },
                onRemove: { editing.send(.workItemRemoved(item.id)) }
            )
        }
        Section {
            Button("maintenance.add.work_item", systemImage: "plus") { showsAddItem = true }
        }
        .sheet(isPresented: $showsAddItem) {
            IOSMaintenanceEditorAddItemSheet(catalog: catalog) { partID, workType in
                editing.send(.workItemAdded(partID, workType))
            }
        }
    }
}
#endif
