#if os(iOS)
import SwiftUI
import ZD8Domain

/// 明細1件分の入力セクションです。部品と作業の型に合った欄だけを出します。
struct IOSMaintenanceEditorWorkItemSection: View {
    /// 入力中の明細です。
    let item: MaintenanceWorkItem
    /// 部品と項目の定義です。
    let catalog: MaintenanceCatalog
    /// 記録に添付済みの写真です。明細への紐づけに使います。
    let photos: [MaintenancePhoto]
    /// 部品が未選択で部品名も空であることを示す問題があるかを示します。
    let hasMissingPartIssue: Bool
    /// 明細が変わった時に新しい明細を渡す処理です。
    let onChange: (MaintenanceWorkItem) -> Void
    /// 明細の削除を依頼する処理です。
    let onRemove: () -> Void

    /// 明細の入力欄を1つのセクションに並べます。
    ///
    /// 責務: 部品名と作業の型、項目の入力、次回目安、費用、メモ、写真の紐づけ、削除を並べます。
    var body: some View {
        Section {
            workTypePicker
            if item.partID == nil || label.partLocalizationKey == nil {
                TextField("maintenance.field.component", text: binding(\.customPartName))
            }
            if hasMissingPartIssue {
                Label("maintenance.issue.missing_part", systemImage: "exclamationmark.circle")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
            }
            IOSMaintenanceEditorFieldGroups(item: item, catalog: catalog, onChange: onChange)
            IOSMaintenanceEditorNextDueRow(nextDue: binding(\.nextDue))
            TextField("maintenance.field.item_cost", value: binding(\.cost), format: .number)
                .keyboardType(.decimalPad)
            TextField("maintenance.field.item_notes", text: binding(\.notes), axis: .vertical)
            if !photos.isEmpty {
                IOSMaintenanceEditorPhotoLinkRow(photos: photos, linkedIDs: binding(\.photoIDs))
            }
            Button("maintenance.remove", role: .destructive, action: onRemove)
        } header: {
            header
        }
    }

    /// 部品名の見出しです。部品がなければ入力した部品名を出します。
    @ViewBuilder
    private var header: some View {
        if let key = label.partLocalizationKey {
            Text(LocalizedStringKey(key))
        } else {
            Text(label.customPartName)
        }
    }

    /// 部品と作業の型の表示用の値です。
    private var label: MaintenanceWorkItemLabel {
        MaintenanceWorkItemLabel.make(item: item, catalog: catalog)
    }

    /// 部品に使える作業の型から選ぶ欄です。
    private var workTypePicker: some View {
        Picker("maintenance.field.operation", selection: binding(\.workType)) {
            ForEach(label.availableWorkTypes, id: \.self) { type in
                Text(LocalizedStringKey(type.localizationKey)).tag(type)
            }
        }
    }

    /// 明細の1項目を読み書きする Binding です。変更は明細ごと送ります。
    ///
    /// 責務: 項目の変更を、変更後の明細を渡す操作へ変換します。
    /// - Parameter keyPath: 明細の書き込める項目。
    /// - Returns: 入力欄へ渡す Binding。
    private func binding<Value>(_ keyPath: WritableKeyPath<MaintenanceWorkItem, Value>) -> Binding<Value> {
        Binding(
            get: { item[keyPath: keyPath] },
            set: { value in
                var changed = item
                changed[keyPath: keyPath] = value
                onChange(changed)
            }
        )
    }
}
#endif
