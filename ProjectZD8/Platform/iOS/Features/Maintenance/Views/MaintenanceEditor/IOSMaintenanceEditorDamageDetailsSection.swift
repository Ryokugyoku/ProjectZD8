#if os(iOS)
import SwiftUI
import ZD8Domain

/// 傷の大きさ・cm・発見場所・原因・修理の記録を入力するセクションです。
struct IOSMaintenanceEditorDamageDetailsSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing
    /// 修理の記録として選べる記録です。
    let repairRecords: [MaintenanceRecord]
    /// 見出しに使うカタログです。
    let catalog: MaintenanceCatalog

    /// 詳細の入力欄を並べます。
    ///
    /// 責務: 各欄の変更を傷の記録へ書き込みます。
    var body: some View {
        Section("maintenance.damage.section.details") {
            sizePicker
            HStack {
                TextField("maintenance.damage.field.size_cm", value: editing.damageBinding(\.sizeCentimeters), format: .number)
                    .keyboardType(.decimalPad)
                Text("maintenance.damage.unit.cm")
                    .foregroundStyle(.secondary)
                    .frame(minWidth: IOSMaintenanceMetrics.damageUnitMinWidth, alignment: .leading)
            }
            TextField("maintenance.damage.field.discovered_place", text: editing.damageBinding(\.discoveredPlace))
            causePicker
            IOSMaintenanceEditorDamageRepairPicker(
                selection: editing.damageBinding(\.repairRecordID),
                records: repairRecords,
                catalog: catalog
            )
        }
    }

    /// 大きさの選択です。
    private var sizePicker: some View {
        Picker("maintenance.damage.field.size", selection: editing.damageBinding(\.size)) {
            Text("maintenance.field.choice.none").tag(MaintenanceDamageSize?.none)
            ForEach(MaintenanceDamageSize.allCases, id: \.self) { size in
                Text(LocalizedStringKey(size.localizationKey)).tag(Optional(size))
            }
        }
    }

    /// 原因の選択です。
    private var causePicker: some View {
        Picker("maintenance.damage.field.cause", selection: editing.damageBinding(\.cause)) {
            Text("maintenance.field.choice.none").tag(MaintenanceDamageCause?.none)
            ForEach(MaintenanceDamageCause.allCases, id: \.self) { cause in
                Text(LocalizedStringKey(cause.localizationKey)).tag(Optional(cause))
            }
        }
    }
}
#endif
