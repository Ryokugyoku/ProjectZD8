#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の解析の「ルート」表示で、大画面地図・Liquid Glass オーバーレイピル・色分け指標チップ・凡例・注記を描画します。
struct MacOSSessionLogAnalysisRouteMapCard: View {
    /// 表示するセッションです。
    let session: ConnectionSession
    /// 走行ルートの表示状態です。
    let state: RouteAnalysisState
    /// 走行サマリー（推定距離算出用）です。
    let performanceSummary: SessionPerformanceSummary
    /// 地図に描くレイヤー内容です。
    let layers: RouteAnalysisMapLayers
    /// 色分けの元を選択する操作を送出します。
    let onSelectColorSource: (RouteAnalysisColorSource) -> Void
    /// 地図上のルート座標を選択する操作を送出します。
    let onCoordinateSelected: (GeoCoordinate) -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 大画面地図と操作バー・凡例カードを描画します。
    ///
    /// 責務: 地図上に距離とカラーランプの Liquid Glass ピルを重ね、地図下に色分け指標・詳細凡例・注記を配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            mapCanvas
            bottomControls
        }
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 地図キャンバスと右上距離・左下カラーランプのフローティングピルです。
    private var mapCanvas: some View {
        ZStack(alignment: .topTrailing) {
            RouteMapView(
                lines: layers.lines,
                markers: layers.markers,
                directionMarkers: directionMarkers,
                bounds: layers.bounds,
                focus: state.cursor?.coordinate,
                interaction: .explorable,
                accessibilityLabelKey: "history.route.map.accessibility",
                onCoordinateSelected: onCoordinateSelected
            )
            .frame(minHeight: MacOSRouteAnalysisMetrics.mapMinHeight)
            .clipShape(DesignRadiusTokens.shape(DesignRadiusTokens.lg))
            .accessibilityIdentifier("macos-analysis-route-map")

            if let distanceText = resolvedDistanceText {
                distanceBadge(distanceText)
                    .padding(DesignSpacingTokens.md)
            }
        }
        .overlay(alignment: .bottomLeading) {
            if showsRampPreview {
                compactLegendPill
                    .padding(DesignSpacingTokens.md)
            }
        }
    }

    /// 環境レイヤー選択時または風向矢印存在時に地図へ渡す汎用方向マーカー列です。
    private var directionMarkers: [RouteMapDirectionMarker] {
        guard state.selectedColorSource == .environment || !layers.windArrows.isEmpty else {
            return []
        }
        return RouteAnalysisWindArrow.directionMarkers(from: layers.windArrows, locale: locale)
    }

    /// 地図直下の色分け指標チップ・詳細凡例・注記です。
    private var bottomControls: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            let menuContent = RouteAnalysisColorSourceMenuContent(
                options: state.colorSourceOptions,
                selectedSource: state.selectedColorSource
            )
            if menuContent.isVisible {
                MacOSSessionLogAnalysisRouteColorSourceBar(content: menuContent, onSelect: onSelectColorSource)
            }
            MacOSSessionLogAnalysisRouteLegend(entries: layers.legend)
            if !state.noticeKeys.isEmpty {
                notices
            }
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.bottom, DesignSpacingTokens.lg)
    }

    /// 地図右上に浮かぶ走行距離 Liquid Glass バッジです。
    ///
    /// 責務: 計測または推定された走行距離を半透明のガラスピルとして地図右上に表示します。
    private func distanceBadge(_ text: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text(verbatim: text)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.xs)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.capsule, isInteractive: false))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("macos-analysis-route-distance-badge")
    }

    /// 地図左下に浮かぶ簡易カラーランプ凡例ピルです。
    private var compactLegendPill: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            HStack(spacing: 3) {
                ForEach(0..<SequentialColorRamp.stepCount, id: \.self) { step in
                    Circle()
                        .fill(SequentialColorRamp.color(step: step))
                        .frame(width: 8, height: 8)
                }
            }
            .accessibilityHidden(true)
            Text("analysis.route.legend.low")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: "→")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
            Text("analysis.route.legend.high")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.xs)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.standard, isInteractive: false))
        .accessibilityHidden(true)
    }

    /// 連続色ランプ凡例ピルを表示すべきか判定します。
    private var showsRampPreview: Bool {
        layers.legend.contains { entry in
            if case .ramp = entry.category { return true }
            return false
        }
    }

    /// 色分けに関する注記一覧です。
    private var notices: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            ForEach(Array(state.noticeKeys.enumerated()), id: \.offset) { _, key in
                Label(LocalizedStringKey(key), systemImage: "info.circle")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 記録距離または車速積算の推定距離がある場合のみ現在ロケールで整形して返します。
    private var resolvedDistanceText: String? {
        SessionLogAnalysisTextFormatter(locale: locale)
            .availableDistanceText(session: session, summary: performanceSummary)
    }
}
#endif
