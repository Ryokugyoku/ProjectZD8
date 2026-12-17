#if os(macOS)
import CoreGraphics

/// macOS のセッション詳細の走行ルートカードと拡大シートで用いる固定レイアウト寸法定数です。
enum MacOSDrivingRouteDetailMetrics {
    /// カードの中の地図の高さです。
    static let mapHeight: CGFloat = 280
    /// 地図の右に置く列（見出し・要約・注記・操作）の幅です。
    static let sideColumnWidth: CGFloat = 260
    /// 「大きく表示」のシートの幅です。
    static let sheetWidth: CGFloat = 960
    /// 「大きく表示」のシートの高さです。
    static let sheetHeight: CGFloat = 680
    /// シートの下端の帯で、注記の列に許す最大の幅です。
    static let sheetNoticeMaxWidth: CGFloat = 390
    /// 読み込み中・理由・失敗の表示の最小の高さです。
    static let statusMinHeight: CGFloat = 140
}
#endif
