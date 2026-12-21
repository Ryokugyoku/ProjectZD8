#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の解析の「ルート」で、色分け地図・Liquid Glass オーバーレイ・指標選択・凡例・注記をまとめるカードです。
struct IOSSessionLogAnalysisRouteMapCard: View {
    /// 方向マーカーの日時・風速書式に使う環境ロケールです。
    @Environment(\.locale) private var locale
    /// 地図に描く線・端の印・表示範囲・凡例です。
    let layers: RouteAnalysisMapLayers
    /// グラフと連動して表示する現在位置です。
    let focus: GeoCoordinate?
    /// 右上ピルに表示する走行距離文字列です。未確定時は `nil` です。
    let distanceText: String?
    /// 色分けの選択肢一覧です。
    let colorSourceOptions: [RouteAnalysisColorSourceOption]
    /// 選択中の色分け指標または重ね合わせです。
    let selectedColorSource: RouteAnalysisColorSource?
    /// 地図・色分けに関する注記キーです。
    let noticeKeys: [String]
    /// 色分けの元を選択した際のアクションです。
    let onColorSourceSelect: (RouteAnalysisColorSource) -> Void
    /// 地図上の座標をタップした際のアクションです。
    let onCoordinateSelected: (GeoCoordinate) -> Void

    /// 地図カード全体を描画します。
    ///
    /// 責務: 上段に Liquid Glass オーバーレイ付きの走行地図を配置し、下段に色分け切替・詳細凡例・注記を並べます。
    var body: some View {
        let menuContent = RouteAnalysisColorSourceMenuContent(
            options: colorSourceOptions,
            selectedSource: selectedColorSource
        )
        VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.cardSpacing) {
            Text("analysis.route.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("analysis.route.subtitle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            mapContainer
            if menuContent.isVisible {
                IOSSessionLogAnalysisRouteColorSourceMenu(content: menuContent, onSelect: onColorSourceSelect)
            }
            IOSSessionLogAnalysisRouteLegend(entries: layers.legend)
            noticesList
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 地図本体と右上距離・左下カラーランプの Liquid Glass ピルを重ねた領域です。
    private var mapContainer: some View {
        RouteMapView(
            lines: layers.lines,
            markers: layers.markers,
            directionMarkers: directionMarkers,
            bounds: layers.bounds,
            focus: focus,
            interaction: .explorable,
            accessibilityLabelKey: "history.route.map.accessibility",
            onCoordinateSelected: onCoordinateSelected
        )
        .frame(height: IOSRouteAnalysisMetrics.mapHeight)
        .clipShape(DesignRadiusTokens.shape(IOSRouteAnalysisMetrics.mapCornerRadius))
        .overlay(alignment: .topTrailing) {
            if let distanceText {
                distancePill(text: distanceText)
                    .padding(IOSRouteAnalysisMetrics.floatingOverlayPadding)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if showsRampPreview {
                rampPreviewPill
                    .padding(IOSRouteAnalysisMetrics.floatingOverlayPadding)
            }
        }
        .accessibilityIdentifier("ios-analysis-route-map")
    }

    /// 環境レイヤー選択時または風向矢印存在時に地図へ渡す汎用方向マーカー列です。
    private var directionMarkers: [RouteMapDirectionMarker] {
        guard selectedColorSource == .environment || !layers.windArrows.isEmpty else {
            return []
        }
        return RouteAnalysisWindArrow.directionMarkers(from: layers.windArrows, locale: locale)
    }

    /// 右上に浮かぶ距離表示ピルです。
    ///
    /// 責務: 確定または推定された走行距離を等幅数字付きの Liquid Glass ピルとして表示します。
    /// - Parameter text: 整形済みの距離文字列。
    /// - Returns: Liquid Glass 距離ピル。
    private func distancePill(text: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: "road.lanes")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .padding(.horizontal, IOSRouteAnalysisMetrics.floatingPillHorizontalPadding)
        .padding(.vertical, IOSRouteAnalysisMetrics.floatingPillVerticalPadding)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.capsule, isInteractive: false))
        .accessibilityElement(children: .combine)
    }

    /// 左下に浮かぶシアン〜オレンジのカラーランプ簡易凡例ピルです。
    private var rampPreviewPill: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Circle()
                    .fill(SequentialColorRamp.color(step: 0))
                    .frame(width: 8, height: 8)
                Text("analysis.route.legend.low")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
            Divider().frame(height: 10)
            HStack(spacing: DesignSpacingTokens.xs) {
                Circle()
                    .fill(SequentialColorRamp.color(step: SequentialColorRamp.stepCount - 1))
                    .frame(width: 8, height: 8)
                Text("analysis.route.legend.high")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
        }
        .padding(.horizontal, IOSRouteAnalysisMetrics.floatingPillHorizontalPadding)
        .padding(.vertical, IOSRouteAnalysisMetrics.floatingPillVerticalPadding)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.capsule, isInteractive: false))
        .accessibilityHidden(true)
    }

    /// 連続色ランプ凡例ピルを表示すべきか判定します。
    private var showsRampPreview: Bool {
        layers.legend.contains { entry in
            if case .ramp = entry.category { return true }
            return false
        }
    }

    /// 注記一覧です。
    @ViewBuilder
    private var noticesList: some View {
        if !noticeKeys.isEmpty {
            VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.noticeSpacing) {
                ForEach(Array(noticeKeys.enumerated()), id: \.offset) { _, key in
                    Label(LocalizedStringKey(key), systemImage: "info.circle")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
#endif
