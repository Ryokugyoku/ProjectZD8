#if os(iOS)
import SwiftUI

/// iPhone のセッション詳細で、走行ルートを操作できない固定の地図と要約・注記を表示します。
struct IOSConnectionSessionDetailRouteCard: View {
    /// 走行ルートの読み込みの段階です。
    let phase: DrivingRouteDetailPhase
    /// 地図を大きく表示する要求を、表示する内容とともに送出します。
    let onExpand: (DrivingRouteMapContent) -> Void
    /// 再試行の要求を送出します。
    let onRetry: () -> Void

    /// 見出しと、段階に応じた中身を描画します。
    ///
    /// 責務: 地図を描ける段階では地図・要約・注記を、それ以外では状態の表示を配置します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSDrivingRouteDetailMetrics.cardSpacing) {
            if case let .loaded(content) = phase {
                expandHeader(content)
                loaded(content)
            } else {
                IOSConnectionSessionDetailRouteStatus(phase: phase, onRetry: onRetry)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-history-route-card")
    }

    /// 地図を大きく表示する操作行です。
    ///
    /// 責務: 地図を描ける段階だけ「地図を大きく表示」ボタンを配置します。
    /// - Parameter content: 拡大表示する走行ルート内容。
    /// - Returns: 拡大操作のヘッダー行。
    private func expandHeader(_ content: DrivingRouteMapContent) -> some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                onExpand(content)
            } label: {
                Label("history.route.expand", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-history-route-card-expand")
        }
    }

    /// 地図を描ける段階の中身を作ります。
    ///
    /// 責務: 操作できない地図・要約・注記を縦に並べます。
    /// - Parameter content: 地図に描く内容・要約・注記。
    /// - Returns: 中身の View。
    private func loaded(_ content: DrivingRouteMapContent) -> some View {
        VStack(alignment: .leading, spacing: IOSDrivingRouteDetailMetrics.cardSpacing) {
            RouteMapView(
                lines: content.geometry.polylines,
                markers: content.geometry.markers,
                bounds: content.geometry.bounds,
                focus: nil,
                interaction: .fixed,
                accessibilityLabelKey: "history.route.map.accessibility"
            )
            .frame(height: IOSDrivingRouteDetailMetrics.mapHeight)
            .clipShape(DesignRadiusTokens.shape(DesignRadiusTokens.md))
            IOSConnectionSessionDetailRouteSummary(summary: content.summary, rawSummary: content.rawSummary)
            Text("history.route.summary.distance_difference_note")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            IOSConnectionSessionDetailRouteNotices(noticeKeys: content.noticeKeys)
        }
    }
}
#endif
