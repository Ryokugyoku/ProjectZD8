#if os(macOS)
import CoreGraphics

/// macOS のセッション詳細の走行ルートカードと拡大シートで用いる固定レイアウト寸法定数です。
enum MacOSDrivingRouteDetailMetrics {
    /// カードの中の地図の高さです。
    static let mapHeight: CGFloat = 280
    /// 地図の右に置く列（見出し・要約・注記・操作）の幅です。
    static let sideColumnWidth: CGFloat = 260
    /// 「大きく表示」のシートの最小幅です。
    static let sheetMinWidth: CGFloat = 680
    /// 「大きく表示」のシートの標準幅です。
    static let sheetIdealWidth: CGFloat = 920
    /// 「大きく表示」のシートの最大幅です。
    static let sheetMaxWidth: CGFloat = 1_120
    /// 「大きく表示」のシートの最小高さです。
    static let sheetMinHeight: CGFloat = 480
    /// 「大きく表示」のシートの標準高さです。
    static let sheetIdealHeight: CGFloat = 640
    /// 「大きく表示」のシートの最大高さです。
    static let sheetMaxHeight: CGFloat = 820
    /// シートの下端の帯で、注記の列に許す最大の幅です。
    static let sheetNoticeMaxWidth: CGFloat = 390
    /// 読み込み中・理由・失敗の表示の最小の高さです。
    static let statusMinHeight: CGFloat = 140
}
#endif
