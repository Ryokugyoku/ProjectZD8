#if os(iOS)
import SwiftUI
import ZD8Domain

/// 傷の種類をチップで選ぶセクションです。
struct IOSMaintenanceEditorDamageKindSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 種類のチップを並べます。
    ///
    /// 責務: 選んだ種類を傷の記録へ書き込みます。
    var body: some View {
        Section("maintenance.damage.section.kind") {
            IOSMaintenanceDamageChips(
                values: MaintenanceDamageKind.allCases,
                selected: editing.draft.damage?.kind,
                titleKey: { $0.localizationKey },
                onSelect: { editing.damageBinding(\.kind).wrappedValue = $0 }
            )
        }
    }
}
#endif
