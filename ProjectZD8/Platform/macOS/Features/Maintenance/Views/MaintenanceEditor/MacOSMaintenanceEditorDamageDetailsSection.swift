#if os(macOS)
import SwiftUI
import ZD8Domain

/// 傷の大きさ・cm・発見場所・原因・修理の記録と、日時・走行距離・メモを入力する区画です。
struct MacOSMaintenanceEditorDamageDetailsSection: View {
    /// 傷の入力の読み書きの窓口です。
    let editing: MacOSMaintenanceDamageDraftEditing
    /// 修理の記録として選べる記録です。
    let repairRecords: [MaintenanceRecord]
    /// 見出しに使うカタログです。
    let catalog: MaintenanceCatalog

    /// 詳細の入力欄を表にして並べます。
    ///
    /// 責務: 各欄の変更を傷の記録・記録の共通項目へ書き込みます。
    var body: some View {
        GroupBox("maintenance.damage.section.details") {
            Grid(alignment: .leading, horizontalSpacing: DesignSpacingTokens.lg, verticalSpacing: DesignSpacingTokens.md) {
                GridRow { Text("maintenance.damage.field.size"); sizePicker }
                GridRow {
                    Text("maintenance.damage.field.size_cm")
                    HStack {
                        TextField("", value: editing.damageBinding(\.sizeCentimeters), format: .number)
                            .labelsHidden()
                            .designNumericFont(DesignTypographyTokens.body)
                            .frame(width: MacOSMaintenanceMetrics.numberFieldWidth)
                        Text("maintenance.damage.unit.cm").foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
                GridRow {
                    Text("maintenance.damage.field.discovered_place")
                    TextField("", text: editing.damageBinding(\.discoveredPlace)).labelsHidden()
                }
                GridRow { Text("maintenance.damage.field.cause"); causePicker }
                GridRow {
                    Text("maintenance.damage.field.repair_record")
                    MacOSMaintenanceEditorDamageRepairPicker(
                        selection: editing.damageBinding(\.repairRecordID),
                        records: repairRecords,
                        catalog: catalog
                    )
                }
                recordRows
            }
            .padding(DesignSpacingTokens.md)
        }
    }

    /// 発見日時・走行距離・メモの行です。
    @ViewBuilder
    private var recordRows: some View {
        GridRow {
            Text("maintenance.field.performed_at")
            DatePicker("", selection: editing.binding(\.performedAt)).labelsHidden()
        }
        GridRow {
            Text("maintenance.field.odometer")
            TextField("", value: editing.binding(\.odometerKilometers), format: .number)
                .labelsHidden()
                .designNumericFont(DesignTypographyTokens.body)
                .frame(width: MacOSMaintenanceMetrics.numberFieldWidth)
        }
        GridRow {
            Text("maintenance.field.notes")
            TextField("", text: editing.binding(\.notes), axis: .vertical).labelsHidden().lineLimit(3...10)
        }
    }

    /// 大きさの選択です。
    private var sizePicker: some View {
        Picker("", selection: editing.damageBinding(\.size)) {
            Text("maintenance.field.choice.none").tag(MaintenanceDamageSize?.none)
            ForEach(MaintenanceDamageSize.allCases, id: \.self) { size in
                Text(LocalizedStringKey(size.localizationKey)).tag(Optional(size))
            }
        }
        .labelsHidden()
        .fixedSize()
    }

    /// 原因の選択です。
    private var causePicker: some View {
        Picker("", selection: editing.damageBinding(\.cause)) {
            Text("maintenance.field.choice.none").tag(MaintenanceDamageCause?.none)
            ForEach(MaintenanceDamageCause.allCases, id: \.self) { cause in
                Text(LocalizedStringKey(cause.localizationKey)).tag(Optional(cause))
            }
        }
        .labelsHidden()
        .fixedSize()
    }
}
#endif
