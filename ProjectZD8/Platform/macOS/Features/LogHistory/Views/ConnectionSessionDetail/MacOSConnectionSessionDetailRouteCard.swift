#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、走行ルートを全幅のカードとして表示します。
struct MacOSConnectionSessionDetailRouteCard: View {
    /// 走行ルートの読み込みの段階です。
    let phase: DrivingRouteDetailPhase
    /// 地図を大きく表示する操作です。
    let onExpand: () -> Void
    /// 読み込みの再試行を送出します。
    let onRetry: () -> Void

    /// 段階に応じた中身をカードの枠に入れて描画します。
    ///
    /// 責務: 地図を描ける時は地図と右の列を、それ以外は見出しと状態の表示をカードへ描きます。
    var body: some View {
        Group {
            if case .loaded(let content) = phase {
                loadedContent(content)
            } else {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                    header
                    MacOSConnectionSessionDetailRouteStatus(phase: phase, onRetry: onRetry)
                }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-history-route-card")
    }

    /// 地図のアイコンと「走行ルート」の見出しです。
    private var header: some View {
        Label("history.route.title", systemImage: "map")
            .font(DesignTypographyTokens.cardTitle)
            .foregroundStyle(DesignColorTokens.textPrimary)
    }

    /// 地図を描ける時の中身です。
    ///
    /// 責務: 固定操作のルート地図と要約・注記・拡大ボタンを持つ右列を横並びで配置します。
    private func loadedContent(_ content: DrivingRouteMapContent) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.lg) {
            RouteMapView(
                lines: content.geometry.polylines,
                markers: content.geometry.markers,
                bounds: content.geometry.bounds,
                focus: nil,
                interaction: .fixed,
                accessibilityLabelKey: "history.route.map.accessibility"
            )
            .frame(maxWidth: .infinity)
            .frame(height: MacOSDrivingRouteDetailMetrics.mapHeight)
            .clipShape(DesignRadiusTokens.shape(DesignRadiusTokens.md))

            sideColumn(content)
                .frame(width: MacOSDrivingRouteDetailMetrics.sideColumnWidth, alignment: .leading)
                .frame(minHeight: MacOSDrivingRouteDetailMetrics.mapHeight, alignment: .top)
        }
    }

    /// 地図の右に置く列です。
    ///
    /// 責務: ルート見出し・要約指標・注記・全画面拡大ボタンを縦に整列します。
    private func sideColumn(_ content: DrivingRouteMapContent) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            header
            MacOSConnectionSessionDetailRouteSummary(
                summary: content.summary,
                rawSummary: content.rawSummary,
                isHorizontal: false
            )
            Text("history.route.summary.distance_difference_note")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            MacOSConnectionSessionDetailRouteNotices(noticeKeys: content.noticeKeys)
            Spacer(minLength: 0)
            Button(action: onExpand) {
                Label("history.route.expand", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("macos-history-route-expand")
        }
    }
}
#endif
