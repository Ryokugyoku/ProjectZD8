#if os(macOS)
import SwiftUI
import ZD8Domain

/// 明細の入力項目を、区分の見出しつきで並べます。
struct MacOSMaintenanceEditorFieldGroupView: View {
    /// 表示する区分です。
    let group: MaintenanceFieldGroup
    /// 編集する明細です。
    let item: MaintenanceWorkItem
    /// 明細の変更を通知する処理です。
    let onChange: (MaintenanceWorkItem) -> Void

    /// 見出しと入力欄を縦に並べます。
    ///
    /// 責務: 入力欄の変更を明細の項目値の更新へ変えて通知します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(group.kind.localizationKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            ForEach(group.fields, id: \.id) { field in
                MacOSMaintenanceFieldInput(definition: field, value: item.fieldValues[field.id]) { value in
                    onChange(MaintenanceFieldValueEditing.updating(item, field: field.id, value: value))
                }
            }
        }
    }
}
#endif
