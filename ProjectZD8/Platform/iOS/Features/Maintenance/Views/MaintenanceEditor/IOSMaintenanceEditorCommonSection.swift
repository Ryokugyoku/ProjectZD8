#if os(iOS)
import SwiftUI

/// 入力の共通欄(日付・走行距離・実施者・費用・作業中・表題・メモ)です。
struct IOSMaintenanceEditorCommonSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 共通欄を1つのセクションにまとめます。
    ///
    /// 責務: 記録全体に関わる項目の入力欄を並べます。
    var body: some View {
        Section("maintenance.section.overview") {
            DatePicker(
                "maintenance.field.performed_at",
                selection: editing.binding(\.performedAt),
                displayedComponents: [.date, .hourAndMinute]
            )
            TextField("maintenance.field.odometer", value: editing.binding(\.odometerKilometers), format: .number)
                .keyboardType(.decimalPad)
            IOSMaintenanceEditorPerformerRow(performer: editing.binding(\.performer))
            TextField("maintenance.field.total_cost", value: editing.binding(\.totalCost), format: .number)
                .keyboardType(.decimalPad)
            Toggle("maintenance.field.in_progress", isOn: inProgress)
            TextField("maintenance.field.title_optional", text: editing.binding(\.editedTitle))
            TextField("maintenance.field.notes", text: editing.binding(\.notes), axis: .vertical)
                .lineLimit(IOSMaintenanceMetrics.notesLineRange)
        }
    }

    /// 作業中かどうかを記録の状態へ結ぶ Binding です。
    private var inProgress: Binding<Bool> {
        let status = editing.binding(\.status)
        return Binding(
            get: { MaintenanceRecordEditing.isInProgress(status.wrappedValue) },
            set: { status.wrappedValue = MaintenanceRecordEditing.status(isInProgress: $0) }
        )
    }
}
#endif
