#if os(macOS)
import SwiftUI

/// 傷の修理状態(未修理・修理予定・修理済み)を選ぶ区画です。
struct MacOSMaintenanceEditorDamageStatusSection: View {
    /// 傷の入力の読み書きの窓口です。
    let editing: MacOSMaintenanceDamageDraftEditing
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 状態を切り替える Picker です。
    ///
    /// 責務: 選んだ状態を傷の記録へ書き込み、現在の状態を状態の色で示します。
    var body: some View {
        GroupBox("maintenance.damage.section.status") {
            HStack(spacing: 14 * metrics.scale) {
                Picker("", selection: editing.damageBinding(\.status)) {
                    ForEach(MaintenanceDamageStatus.allCases, id: \.self) { status in
                        Text(LocalizedStringKey(status.localizationKey)).tag(status)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
                Label(LocalizedStringKey(editing.report.status.localizationKey), systemImage: "circle.fill")
                    .font(.footnote)
                    .foregroundStyle(editing.report.status.macOSColor)
                Spacer()
            }
            .padding(12 * metrics.scale)
        }
    }
}
#endif
