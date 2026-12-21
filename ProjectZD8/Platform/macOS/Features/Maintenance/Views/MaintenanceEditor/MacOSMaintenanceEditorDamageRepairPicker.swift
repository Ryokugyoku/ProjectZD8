#if os(macOS)
import SwiftUI
import ZD8Domain

/// 傷に結ぶ修理の整備記録を選ぶ Picker です。
struct MacOSMaintenanceEditorDamageRepairPicker: View {
    /// 選んだ修理の記録 ID です。nil なら結びません。
    @Binding var selection: MaintenanceRecordID?
    /// 選べる整備記録です。
    let records: [MaintenanceRecord]
    /// 見出しに使うカタログです。
    let catalog: MaintenanceCatalog

    /// 「なし」と、候補の記録を日付つきで並べます。
    ///
    /// 責務: 選んだ記録 ID を傷の記録へ渡します。
    var body: some View {
        Picker("", selection: $selection) {
            Text("maintenance.field.choice.none").tag(MaintenanceRecordID?.none)
            ForEach(records) { record in
                HStack {
                    MacOSMaintenanceRecordHeadlineText(record: record, catalog: catalog)
                    Text(record.performedAt, format: .dateTime.year().month().day())
                }
                .tag(Optional(record.id))
            }
        }
        .labelsHidden()
        .fixedSize()
    }
}
#endif
