#if os(iOS)
import SwiftUI
import ZD8Domain

/// 車の図で傷の場所を選ぶセクションです。
struct IOSMaintenanceEditorDamageDiagramSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 車の図と、選んだ場所の名前を並べます。
    ///
    /// 責務: 図のタップを場所の入り切りとして送ります。
    var body: some View {
        Section("maintenance.damage.section.diagram") {
            IOSMaintenanceDamageDiagram(
                selectedLocations: locations,
                markers: [],
                onLocationTap: { editing.toggleDamageLocation($0) },
                onMarkerTap: nil
            )
            Text(selectedNames)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    /// 選んだ場所です。
    private var locations: [MaintenanceDamageLocation] {
        editing.draft.damage?.locations ?? []
    }

    /// 選んだ場所の名前の一覧です。未選択なら案内を出します。
    private var selectedNames: String {
        guard !locations.isEmpty else { return String(localized: "maintenance.damage.diagram.hint") }
        return ListFormatter.localizedString(
            byJoining: locations.map { String(localized: String.LocalizationValue($0.localizationKey)) }
        )
    }
}
#endif
