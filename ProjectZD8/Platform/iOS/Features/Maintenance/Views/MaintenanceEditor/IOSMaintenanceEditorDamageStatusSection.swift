#if os(iOS)
import SwiftUI
import ZD8Domain

/// 傷の修理状態(未修理・修理予定・修理済み)を選ぶセクションです。
struct IOSMaintenanceEditorDamageStatusSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 状態を切り替える Picker です。
    ///
    /// 責務: 選んだ状態を傷の記録へ書き込み、現在の状態を状態の色で示します。
    var body: some View {
        Section("maintenance.damage.section.status") {
            Picker("maintenance.damage.section.status", selection: editing.damageBinding(\.status)) {
                ForEach(MaintenanceDamageStatus.allCases, id: \.self) { status in
                    Text(LocalizedStringKey(status.localizationKey)).tag(status)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let status = editing.draft.damage?.status {
                Label(LocalizedStringKey(status.localizationKey), systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(status.iosColor)
            }
        }
    }
}
#endif
