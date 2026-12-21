#if os(iOS)
import SwiftUI
import ZD8Domain

/// 明細を追加する時に、部品を領域から選ぶか自由記録にするかを選ぶシートです。
struct IOSMaintenanceEditorAddItemSheet: View {
    /// 部品と作業の型の定義です。
    let catalog: MaintenanceCatalog
    /// 部品(自由記録なら nil)と作業の型が決まった時の処理です。
    let onAdd: (MaintenanceCatalogPartID?, MaintenanceWorkType) -> Void
    /// シートを閉じる環境の操作です。
    @Environment(\.dismiss) private var dismiss

    /// 自由記録の入口と、領域から選ぶ入口を並べます。
    ///
    /// 責務: 追加する明細の部品と作業の型の選択を、追加の操作へ結びます。
    var body: some View {
        NavigationStack {
            List {
                Button { add(nil, .partReplacement) } label: {
                    Label("maintenance.entry.freeform", systemImage: "square.and.pencil")
                }
                NavigationLink {
                    IOSMaintenancePartPicker(catalog: catalog) { partID, workType in add(partID, workType) }
                } label: {
                    Label("maintenance.entry.by_area", systemImage: "list.bullet.indent")
                }
            }
            .navigationTitle("maintenance.add.work_item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("maintenance.cancel") { dismiss() }
                }
            }
        }
    }

    /// 明細の追加を通知してシートを閉じます。
    ///
    /// 責務: 選んだ部品と作業の型で追加を依頼し、シートを閉じます。
    /// - Parameters:
    ///   - partID: 部品 ID。自由記録は nil。
    ///   - workType: 作業の型。
    private func add(_ partID: MaintenanceCatalogPartID?, _ workType: MaintenanceWorkType) {
        onAdd(partID, workType)
        dismiss()
    }
}
#endif
