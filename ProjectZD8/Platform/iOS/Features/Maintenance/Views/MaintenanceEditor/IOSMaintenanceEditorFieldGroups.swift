#if os(iOS)
import SwiftUI
import ZD8Domain

/// 明細の項目を、部品・作業の型・共通・その他の区分ごとに並べます。
struct IOSMaintenanceEditorFieldGroups: View {
    /// 入力中の明細です。
    let item: MaintenanceWorkItem
    /// 部品と項目の定義です。
    let catalog: MaintenanceCatalog
    /// 明細が変わった時に新しい明細を渡す処理です。
    let onChange: (MaintenanceWorkItem) -> Void

    /// 区分の見出しと、区分ごとの入力欄を描画します。
    ///
    /// 責務: `MaintenanceWorkItemFieldLayout` の並びどおりに入力欄を出します。
    var body: some View {
        ForEach(MaintenanceWorkItemFieldLayout.groups(for: item, catalog: catalog), id: \.kind) { group in
            Text(LocalizedStringKey(group.kind.localizationKey))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(group.fields, id: \.id) { definition in
                IOSMaintenanceFieldInput(
                    definition: definition,
                    value: item.fieldValues[definition.id],
                    onChange: { value in
                        onChange(MaintenanceFieldValueEditing.updating(item, field: definition.id, value: value))
                    }
                )
            }
        }
    }
}
#endif
