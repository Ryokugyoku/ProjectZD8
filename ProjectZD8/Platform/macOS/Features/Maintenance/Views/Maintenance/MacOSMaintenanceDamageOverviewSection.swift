#if os(macOS)
import SwiftUI
import ZD8Domain

/// 選択車両の未修理の傷を、車の図の上の印で示す区画です。印を押すとその記録を開きます。
struct MacOSMaintenanceDamageOverviewSection: View {
    /// 未修理の傷の印です。
    let markers: [MaintenanceDamageMarker]
    /// 印を押した時の処理です。記録 ID を渡します。
    let onSelect: (MaintenanceRecordID) -> Void

    /// 見出しと車の図を 1 枚のカードにします。印がなければ何も出しません。
    ///
    /// 責務: 未修理の印の図を描き、押された印を `onSelect` へ渡します。
    @ViewBuilder
    var body: some View {
        if !markers.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(MaintenanceDamageStatus.unrepaired.macOSColor)
                    Text("maintenance.damage.overview.title")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Spacer()
                    Text("\(markers.count)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, DesignSpacingTokens.sm)
                        .padding(.vertical, 2)
                        .background(
                            MaintenanceDamageStatus.unrepaired.macOSColor,
                            in: Capsule(style: DesignRadiusTokens.cornerStyle)
                        )
                }
                MacOSMaintenanceDamageDiagram(
                    selectedLocations: [],
                    markers: markers,
                    onLocationTap: nil,
                    onMarkerTap: onSelect,
                    maxWidth: MacOSMaintenanceMetrics.overviewDiagramMaxWidth
                )
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
            .accessibilityIdentifier("macos-maintenance-damage-overview")
        }
    }
}
#endif
