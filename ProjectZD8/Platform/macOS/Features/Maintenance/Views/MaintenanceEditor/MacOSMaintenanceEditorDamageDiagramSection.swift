#if os(macOS)
import SwiftUI

/// 車の図で傷の場所を選ぶ区画です。
struct MacOSMaintenanceEditorDamageDiagramSection: View {
    /// 傷の入力の読み書きの窓口です。
    let editing: MacOSMaintenanceDamageDraftEditing
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 車の図と、選んだ場所の名前を並べます。
    ///
    /// 責務: 図のタップを場所の入り切りとして送ります。
    var body: some View {
        GroupBox("maintenance.damage.section.diagram") {
            VStack(spacing: 10 * metrics.scale) {
                MacOSMaintenanceDamageDiagram(
                    metrics: metrics,
                    selectedLocations: editing.report.locations,
                    markers: [],
                    onLocationTap: { editing.toggleLocation($0) },
                    onMarkerTap: nil,
                    maxWidth: metrics.diagramMaxWidth
                )
                Text(selectedNames)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(12 * metrics.scale)
            .frame(maxWidth: .infinity)
        }
    }

    /// 選んだ場所の名前の一覧です。未選択なら案内を出します。
    private var selectedNames: String {
        let locations = editing.report.locations
        guard !locations.isEmpty else { return String(localized: "maintenance.damage.diagram.hint") }
        return ListFormatter.localizedString(
            byJoining: locations.map { String(localized: String.LocalizationValue($0.localizationKey)) }
        )
    }
}
#endif
