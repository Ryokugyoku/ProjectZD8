#if os(macOS)
import SwiftUI

/// 傷の種類をチップで選ぶ区画です。
struct MacOSMaintenanceEditorDamageKindSection: View {
    /// 傷の入力の読み書きの窓口です。
    let editing: MacOSMaintenanceDamageDraftEditing
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 種類のチップを並べます。
    ///
    /// 責務: 選んだ種類を傷の記録へ書き込みます。
    var body: some View {
        GroupBox("maintenance.damage.section.kind") {
            MacOSMaintenanceDamageChips(
                metrics: metrics,
                values: MaintenanceDamageKind.allCases,
                selected: editing.report.kind,
                titleKey: { $0.localizationKey },
                onSelect: { editing.damageBinding(\.kind).wrappedValue = $0 }
            )
            .padding(12 * metrics.scale)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
#endif
