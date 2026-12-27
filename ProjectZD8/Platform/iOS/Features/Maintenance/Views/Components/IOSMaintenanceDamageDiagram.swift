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

    /// 選択された損傷場所のハイライトやマーカー表示の文言を解決するための環境ロケールです。
    @Environment(\.locale) private var locale

    /// 前の向きの案内と、領域・印を重ねた図を縦に並べます。
    ///
    /// 責務: 図の領域・場所別マーカーグループの描画と、タップ入力の配送を行います。
    var body: some View {
        let groups = MaintenanceDamageMarkerGroup.grouped(from: markers)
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
                    locationTapLayer(in: proxy.size)
                    ForEach(groups) { group in
                        markerView(for: group, in: proxy.size)
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
            .aspectRatio(IOSMaintenanceMetrics.diagramAspectRatio, contentMode: .fit)
            .frame(maxWidth: IOSMaintenanceMetrics.diagramMaxWidth)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("maintenance.damage.diagram.accessibility"))
        .accessibilityIdentifier("ios-maintenance-damage-diagram")
    }

    /// 部位選択用タップが設定されている場合のみ、図全体へタップ判定レイヤーを配置します。
    ///
    /// 責務: 一覧モード（`onLocationTap == nil`）でのジェスチャ競合を防ぎつつ、編集時の部位タップを処理します。
    @ViewBuilder
    private func locationTapLayer(in size: CGSize) -> some View {
        if let onLocationTap {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { point in
                    guard size.width > 0, size.height > 0 else { return }
                    guard let location = MaintenanceDamageDiagramLayout.location(
                        at: point.x / size.width,
                        y: point.y / size.height
                    ) else { return }
                    onLocationTap(location)
                }
        }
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

    /// グループ内の件数に応じて単一ボタンまたは重複選択メニューを描画します。
    ///
    /// 責務: 1 件時は直接選択ボタンを、複数件時は件数バッジ付きメニューを領域中心へ配置します。
    @ViewBuilder
    private func markerView(for group: MaintenanceDamageMarkerGroup, in size: CGSize) -> some View {
        let center = center(of: group.location, in: size)
        if group.isMultiple {
            multipleMarkerMenu(for: group, at: center)
        } else if let marker = group.markers.first {
            singleMarkerButton(marker, group: group, at: center)
        }
    }

    /// 単一の未修理マーカーボタンを描画します。
    ///
    /// 責務: 44×44pt のヒット領域と既存互換の識別子を保ったマーカーボタンを返します。
    private func singleMarkerButton(
        _ marker: MaintenanceDamageMarker,
        group: MaintenanceDamageMarkerGroup,
        at center: CGPoint
    ) -> some View {
        Button {
            onMarkerTap?(marker.recordID)
        } label: {
            markerDot(count: nil)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(onMarkerTap != nil)
        .position(center)
        .accessibilityLabel(Text(MaintenanceDamageMarkerGroup.accessibilityLabel(for: group, locale: locale)))
        .accessibilityIdentifier("ios-maintenance-damage-marker-\(marker.id)")
    }

    /// 同一部位に複数の未修理マーカーがある場合の選択メニューを描画します。
    ///
    /// 責務: 部位セクション見出し付きの `Menu` から新着順の各記録を選択できるようにします。
    private func multipleMarkerMenu(for group: MaintenanceDamageMarkerGroup, at center: CGPoint) -> some View {
        Menu {
            Section(LocalizedStringKey(group.location.localizationKey)) {
                ForEach(group.markers) { marker in
                    Button(MaintenanceDamageMarkerGroup.menuItemTitle(for: marker, locale: locale)) {
                        onMarkerTap?(marker.recordID)
                    }
                }
            }
        } label: {
            markerDot(count: group.markers.count)
        }
        .allowsHitTesting(onMarkerTap != nil)
        .position(center)
        .accessibilityLabel(Text(MaintenanceDamageMarkerGroup.accessibilityLabel(for: group, locale: locale)))
        .accessibilityIdentifier("ios-maintenance-damage-marker-group-\(group.location.rawValue)")
    }

    /// 未修理の印の点と、複数件時の件数バッジを描画します。
    ///
    /// 責務: クリップを防ぎつつ 44×44pt のタップ領域を確保したマーカー外観を構築します。
    private func markerDot(count: Int?) -> some View {
        ZStack {
            Circle()
                .fill(MaintenanceDamageStatus.unrepaired.iosColor)
                .overlay { Circle().stroke(Color.white, lineWidth: 1.5) }
                .frame(width: IOSMaintenanceMetrics.diagramMarkerSize, height: IOSMaintenanceMetrics.diagramMarkerSize)
            if let count {
                Text("\(count)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, DesignSpacingTokens.xs)
                    .frame(
                        minWidth: IOSMaintenanceMetrics.diagramMarkerBadgeSize,
                        minHeight: IOSMaintenanceMetrics.diagramMarkerBadgeSize
                    )
                    .background(MaintenanceDamageStatus.unrepaired.iosColor, in: Capsule(style: DesignRadiusTokens.cornerStyle))
                    .overlay { Capsule(style: DesignRadiusTokens.cornerStyle).stroke(Color.white, lineWidth: 1) }
                    .offset(
                        x: IOSMaintenanceMetrics.diagramMarkerBadgeOffset,
                        y: -IOSMaintenanceMetrics.diagramMarkerBadgeOffset
                    )
                    .accessibilityHidden(true)
            }
        }
        .frame(width: IOSMaintenanceMetrics.diagramMarkerTapSize, height: IOSMaintenanceMetrics.diagramMarkerTapSize)
        .contentShape(Rectangle())
    }

    /// 指定された場所の領域中心座標を返します。
    ///
    /// 責務: 領域矩形の中央座標を現在の描画サイズへスケーリングして算出します。
    private func center(of location: MaintenanceDamageLocation, in size: CGSize) -> CGPoint {
        let rect = MaintenanceDamageDiagramLayout.regions.first { $0.location == location }?.rect
        return CGPoint(
            x: ((rect?.x ?? 0) + (rect?.width ?? 0) / 2) * size.width,
            y: ((rect?.y ?? 0) + (rect?.height ?? 0) / 2) * size.height
        )
    }
}
#endif
