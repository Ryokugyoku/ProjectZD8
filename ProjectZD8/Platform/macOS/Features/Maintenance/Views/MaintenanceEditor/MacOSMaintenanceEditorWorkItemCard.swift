#if os(macOS)
import SwiftUI

/// 明細1件のカードです。部品、作業の型、区分ごとの入力欄、次回目安、費用、メモ、写真の紐づけを持ちます。
struct MacOSMaintenanceEditorWorkItemCard: View {
    /// 編集する明細です。
    let item: MaintenanceWorkItem
    /// 記録の写真です。紐づけの選択肢になります。
    let photos: [MaintenancePhoto]
    /// 部品・項目の定義です。
    let catalog: MaintenanceCatalog
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 明細の変更を通知する処理です。
    let onChange: (MaintenanceWorkItem) -> Void
    /// 明細の削除を通知する処理です。
    let onRemove: () -> Void

    /// 見出し行、区分ごとの入力欄、次回目安・費用・メモ、写真の紐づけを縦に並べます。
    ///
    /// 責務: 明細の入力を1枚のカードとして配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: 12 * metrics.scale) {
            header
            ForEach(MaintenanceWorkItemFieldLayout.groups(for: item, catalog: catalog), id: \.kind.localizationKey) { group in
                MacOSMaintenanceEditorFieldGroupView(group: group, item: item, metrics: metrics, onChange: onChange)
            }
            MacOSMaintenanceEditorNextDueRow(item: item, metrics: metrics, onChange: onChange)
            HStack {
                Text("maintenance.field.item_cost").frame(width: metrics.fieldLabelWidth, alignment: .leading)
                TextField("", value: bind(\.cost), format: .number).labelsHidden().frame(width: metrics.numberFieldWidth)
            }
            TextField("maintenance.field.item_notes", text: bind(\.notes), axis: .vertical).lineLimit(1...6)
            MacOSMaintenanceEditorPhotoLinks(item: item, photos: photos, metrics: metrics, onChange: onChange)
        }
        .padding(14 * metrics.scale)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: metrics.cardCornerRadius, style: .continuous))
    }

    /// 部品名、作業の型の選択、削除ボタンの行です。
    private var header: some View {
        let label = MaintenanceWorkItemLabel.make(item: item, catalog: catalog)
        return HStack {
            if let key = label.partLocalizationKey {
                Text(LocalizedStringKey(key)).font(.headline)
            } else {
                TextField("maintenance.field.part_name", text: bind(\.customPartName))
            }
            Spacer()
            Picker("maintenance.field.operation", selection: bind(\.workType)) {
                ForEach(label.availableWorkTypes, id: \.self) { Text(LocalizedStringKey($0.localizationKey)).tag($0) }
            }
            .fixedSize()
            Button(role: .destructive, action: onRemove) { Image(systemName: "trash") }
                .help("maintenance.remove")
        }
    }

    /// 明細のプロパティを、変更を通知するBindingへ接続します。
    private func bind<Value>(_ keyPath: WritableKeyPath<MaintenanceWorkItem, Value>) -> Binding<Value> {
        MacOSMaintenanceBinding.make(item, keyPath, onChange: onChange)
    }
}
#endif
