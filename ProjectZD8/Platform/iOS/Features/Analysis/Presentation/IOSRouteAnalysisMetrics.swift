#if os(iOS)
import CoreGraphics

/// iPhone の解析画面の「ルート」の表示（地図・凡例・読み出し・連動グラフ）の寸法です。
enum IOSRouteAnalysisMetrics {
    /// 地図の高さです。縦のスクロールと取り合わないよう抑えます。
    static let mapHeight: CGFloat = 280
    /// 地図の角の半径です。
    static let mapCornerRadius: CGFloat = DesignRadiusTokens.lg
    /// 地図上フローティングピルの外周余白です。
    static let floatingOverlayPadding: CGFloat = DesignSpacingTokens.md
    /// 地図上フローティングピルの内側横余白です。
    static let floatingPillHorizontalPadding: CGFloat = DesignSpacingTokens.md
    /// 地図上フローティングピルの内側縦余白です。
    static let floatingPillVerticalPadding: CGFloat = DesignSpacingTokens.xs
    /// 地図上カラーランプピルの色見本幅です。
    static let rampPreviewWidth: CGFloat = 10
    /// 地図上カラーランプピルの色見本高さです。
    static let rampPreviewHeight: CGFloat = 6
    /// 指標のグラフの高さです。
    static let metricChartHeight: CGFloat = 170
    /// 標高のグラフの高さです。
    static let elevationChartHeight: CGFloat = 130
    /// 上下 2 段チャートの左 Y 軸ラベル幅です（カーソル線の垂直位置を揃えるため統一します）。
    static let yAxisLabelWidth: CGFloat = 48
    /// 凡例の色見本の幅です。
    static let legendSwatchWidth: CGFloat = 18
    /// 凡例の色見本の高さです。
    static let legendSwatchHeight: CGFloat = 6
    /// 凡例の値なしの色見本の破線の線の長さと隙間（pt）です。
    static let legendSwatchDashPattern: [CGFloat] = [3, 2]
    /// 凡例の項目どうしの間隔と、色見本と文字の間隔です。
    static let legendSpacing: CGFloat = DesignSpacingTokens.sm
    /// 凡例の 1 項目に確保する最小の幅です（横に折り返して並べます）。
    static let legendItemMinWidth: CGFloat = 120
    /// 読み出しの項目どうしの間隔です。
    static let readoutSpacing: CGFloat = DesignSpacingTokens.md
    /// カードの中の要素の縦の間隔です。
    static let cardSpacing: CGFloat = DesignSpacingTokens.md
    /// グラフの見出しとグラフの縦の間隔です。
    static let chartSpacing: CGFloat = DesignSpacingTokens.xs
    /// 注記どうしの縦の間隔です。
    static let noticeSpacing: CGFloat = DesignSpacingTokens.xs
    /// 読み込み中・理由・失敗の表示の最小の高さです（地図の場所に出します）。
    static let statusMinHeight: CGFloat = 160
    /// 読み込み中・理由・失敗の表示の中の要素の縦の間隔です。
    static let statusSpacing: CGFloat = DesignSpacingTokens.md
    /// 理由・失敗のアイコンの大きさです。
    static let statusIconSize: CGFloat = 28
    /// 色の段が 1 つ上がるごとに足す線の太さ（pt）です。
    static let rampWidthIncrement: CGFloat = 0.5
    /// 強調する時刻の範囲の線に足す太さ（pt）です。
    static let emphasizedExtraWidth: CGFloat = 2
    /// グラフの選んだ時刻の縦線の太さ（pt）です。
    static let selectionRuleWidth: CGFloat = 1.5
    /// グラフの強調する時刻の範囲の塗りの不透明度です。
    static let highlightOpacity: Double = 0.14
    /// グラフの線の太さ（pt）です。
    static let chartLineWidth: CGFloat = 2
}
#endif
