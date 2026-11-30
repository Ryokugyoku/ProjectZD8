#if os(iOS)
import SwiftUI

/// 傷の発見日時・走行距離・メモを入力するセクションです。
struct IOSMaintenanceEditorDamageRecordSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 日時・走行距離・メモの欄を並べます。
    ///
    /// 責務: 各欄の変更を記録の共通項目へ書き込みます。
    var body: some View {
        Section {
            DatePicker(
                "maintenance.field.performed_at",
                selection: editing.binding(\.performedAt),
                displayedComponents: [.date, .hourAndMinute]
            )
            TextField("maintenance.field.odometer", value: editing.binding(\.odometerKilometers), format: .number)
                .keyboardType(.decimalPad)
            TextField("maintenance.field.notes", text: editing.binding(\.notes), axis: .vertical)
                .lineLimit(IOSMaintenanceMetrics.notesLineRange)
        }
    }
}
#endif
