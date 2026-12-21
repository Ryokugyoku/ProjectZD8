#if os(iOS)
import SwiftUI
import ZD8Domain

/// 車の上面図に傷の場所を描きます。入力では場所のタップを、一覧では未修理の印のタップを受けます。
struct IOSMaintenanceDamageDiagram: View {
    /// 色を塗って示す場所です。
    let selectedLocations: [MaintenanceDamageLocation]
    /// 点で示す未修理の印です。
    let markers: [MaintenanceDamageMarker]
    /// 図の上の場所を押した時の処理です。一覧では nil です。
    let onLocationTap: ((MaintenanceDamageLocation) -> Void)?
    /// 未修理の印を押した時の処理です。入力では nil です。
    let onMarkerTap: ((MaintenanceRecordID) -> Void)?

    /// 前の向きの案内と、領域・印を重ねた図を縦に並べます。
    ///
    /// 責務: 図の領域の描画と、タップ位置の割合を `MaintenanceDamageDiagramLayout` へ渡す接続だけを行います。
    var body: some View {
        VStack(spacing: DesignSpacingTokens.xs) {
            Label("maintenance.damage.diagram.front", systemImage: "arrow.up")
                .font(.caption2)
                .foregroundStyle(.secondary)
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    bodyOutline(in: proxy.size)
                    ForEach(MaintenanceDamageDiagramLayout.regions, id: \.location) { region in
                        regionShape(region, in: proxy.size)
                    }
                    ForEach(markers) { marker in
                        markerButton(marker, in: proxy.size)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { point in
                    guard let location = MaintenanceDamageDiagramLayout.location(
                        at: point.x / proxy.size.width,
                        y: point.y / proxy.size.height
                    ) else { return }
                    onLocationTap?(location)
                }
            }
            .aspectRatio(IOSMaintenanceMetrics.diagramAspectRatio, contentMode: .fit)
            .frame(maxWidth: IOSMaintenanceMetrics.diagramMaxWidth)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("maintenance.damage.diagram.accessibility"))
        .accessibilityIdentifier("ios-maintenance-damage-diagram")
    }

    /// 車体の輪郭です。
    private func bodyOutline(in size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.diagramBodyCornerRadius, style: .continuous)
            .stroke(DesignColorTokens.separator, lineWidth: 1.5)
            .frame(width: size.width * IOSMaintenanceMetrics.diagramBodyWidth, height: size.height)
            .offset(x: size.width * IOSMaintenanceMetrics.diagramBodyX)
    }

    /// 1つの領域です。選ばれていればシアンで塗ります。
    private func regionShape(_ region: MaintenanceDamageDiagramRegion, in size: CGSize) -> some View {
        let isSelected = selectedLocations.contains(region.location)
        return RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.diagramRegionCornerRadius)
            .fill(isSelected ? DesignColorTokens.accentCyan.opacity(0.6) : DesignColorTokens.textPrimary.opacity(0.07))
            .overlay {
                RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.diagramRegionCornerRadius)
                    .stroke(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.separator, lineWidth: 1)
            }
            .frame(width: region.rect.width * size.width, height: region.rect.height * size.height)
            .offset(x: region.rect.x * size.width, y: region.rect.y * size.height)
            .allowsHitTesting(false)
    }

    /// 未修理の印の点です。押すとその記録を開きます。
    private func markerButton(_ marker: MaintenanceDamageMarker, in size: CGSize) -> some View {
        let center = center(of: marker, in: size)
        return Button { onMarkerTap?(marker.recordID) } label: {
            Circle()
                .fill(MaintenanceDamageStatus.unrepaired.iosColor)
                .overlay { Circle().stroke(Color.white, lineWidth: 1.5) }
                .frame(width: IOSMaintenanceMetrics.diagramMarkerSize, height: IOSMaintenanceMetrics.diagramMarkerSize)
                .frame(width: IOSMaintenanceMetrics.diagramMarkerTapSize, height: IOSMaintenanceMetrics.diagramMarkerTapSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(onMarkerTap != nil)
        .position(center)
        .accessibilityLabel(Text(LocalizedStringKey(marker.location.localizationKey)))
        .accessibilityIdentifier("ios-maintenance-damage-marker-\(marker.id)")
    }

    /// 印の中心です。同じ場所の印は横にずらします。
    private func center(of marker: MaintenanceDamageMarker, in size: CGSize) -> CGPoint {
        let region = MaintenanceDamageDiagramLayout.regions.first { $0.location == marker.location }
        let rect = region?.rect
        let sameLocation = markers.filter { $0.location == marker.location }
        let index = sameLocation.firstIndex { $0.id == marker.id } ?? 0
        let shift = CGFloat(index) * IOSMaintenanceMetrics.diagramMarkerStep
        return CGPoint(
            x: ((rect?.x ?? 0) + (rect?.width ?? 0) / 2) * size.width + shift,
            y: ((rect?.y ?? 0) + (rect?.height ?? 0) / 2) * size.height
        )
    }
}
#endif
