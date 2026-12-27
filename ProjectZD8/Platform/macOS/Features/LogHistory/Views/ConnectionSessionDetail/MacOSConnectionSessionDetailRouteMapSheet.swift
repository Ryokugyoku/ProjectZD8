#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、走行ルートの地図を大きく表示するシートです。地図は移動と拡大縮小ができます。
struct MacOSConnectionSessionDetailRouteMapSheet: View {
    /// 地図に描く内容（形・要約・注記）です。
    let content: DrivingRouteMapContent
    /// シートを閉じる操作です。
    let onClose: () -> Void

    /// 見出し・操作できる地図・要約と注記の帯を縦に並べます。
    ///
    /// 責務: シートの寸法を `MacOSDrivingRouteDetailMetrics` に合わせ、閉じる操作を Esc キーにも割り当てます。
    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(DesignColorTokens.separator).frame(height: 1)
            RouteMapView(
                lines: content.geometry.polylines,
                markers: content.geometry.markers,
                bounds: content.geometry.bounds,
                focus: nil,
                interaction: .explorable,
                accessibilityLabelKey: "history.route.map.accessibility"
            )
            Rectangle().fill(DesignColorTokens.separator).frame(height: 1)
            footer
        }
        .frame(
            minWidth: MacOSDrivingRouteDetailMetrics.sheetMinWidth,
            idealWidth: MacOSDrivingRouteDetailMetrics.sheetIdealWidth,
            maxWidth: MacOSDrivingRouteDetailMetrics.sheetMaxWidth,
            minHeight: MacOSDrivingRouteDetailMetrics.sheetMinHeight,
            idealHeight: MacOSDrivingRouteDetailMetrics.sheetIdealHeight,
            maxHeight: MacOSDrivingRouteDetailMetrics.sheetMaxHeight
        )
    }

    /// 題名と「閉じる」の帯です。
    private var header: some View {
        HStack {
            Label("history.route.title", systemImage: "map")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer()
            Button("history.route.close", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// 要約を横に並べ、注記を添えた下端の帯です。
    private var footer: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.lg) {
            MacOSConnectionSessionDetailRouteSummary(
                summary: content.summary,
                rawSummary: content.rawSummary,
                isHorizontal: true
            )
            Spacer(minLength: DesignSpacingTokens.lg)
            MacOSConnectionSessionDetailRouteNotices(noticeKeys: content.noticeKeys)
                .frame(maxWidth: MacOSDrivingRouteDetailMetrics.sheetNoticeMaxWidth, alignment: .leading)
        }
        .padding(DesignSpacingTokens.lg)
    }
}
#endif
