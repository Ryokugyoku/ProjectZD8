#if os(macOS)
import SwiftUI

/// 選択車両の未修理の傷を、車の図の上の印で示す区画です。印を押すとその記録を開きます。
struct MacOSMaintenanceDamageOverviewSection: View {
    /// 未修理の傷の印です。
    let markers: [MaintenanceDamageMarker]
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 印を押した時の処理です。記録 ID を渡します。
    let onSelect: (MaintenanceRecordID) -> Void

    /// 見出しと車の図を1枚のカードにします。印がなければ何も出しません。
    ///
    /// 責務: 未修理の印の図を描き、押された印を `onSelect` へ渡します。
    @ViewBuilder
    var body: some View {
        if !markers.isEmpty {
            VStack(alignment: .leading, spacing: metrics.cardSpacing) {
                Label("maintenance.damage.overview.title", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(MaintenanceDamageStatus.unrepaired.macOSColor)
                MacOSMaintenanceDamageDiagram(
                    metrics: metrics,
                    selectedLocations: [],
                    markers: markers,
                    onLocationTap: nil,
                    onMarkerTap: onSelect,
                    maxWidth: metrics.sidebarDiagramMaxWidth
                )
            }
            .padding(metrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: metrics.cardCornerRadius, style: .continuous))
            .accessibilityIdentifier("macos-maintenance-damage-overview")
        }
    }
}
#endif
