#if os(macOS)
import CoreGraphics

/// macOS のセッション解析画面（統合ツールバー・メイン領域・右 Inspector・ルート地図・連動チャート）の固定寸法定数です。
///
/// `MacOSAppShellMetrics.scale` には依存せず、デザインシステムトークンと協調する固定寸法・比率のみを保持します。
enum MacOSRouteAnalysisMetrics {
    /// 左メインエリアの最小幅（pt）です。
    static let mainMinWidth: CGFloat = 360
    /// メインコンテンツ領域の最大幅（pt）です。
    static let mainContentMaxWidth: CGFloat = 1_180
    /// 右 Inspector ペインの固定幅（pt）です。
    static let inspectorWidth: CGFloat = 300
    /// 戻るボタン・Inspector トグルボタンの標準サイズ（pt）です。
    static let toolbarButtonSize: CGFloat = 32
    /// 地図の最小高さ（pt）です。
    static let mapMinHeight: CGFloat = 340
    /// 指標のグラフの高さ（pt）です。
    static let metricChartHeight: CGFloat = 220
    /// 標高のグラフの高さ（pt）です。
    static let elevationChartHeight: CGFloat = 160
    /// 単一グラフ（推移・相関）の最小高さ（pt）です。
    static let singleChartMinHeight: CGFloat = 300
    /// 上下 2 段連動チャートの Y 軸ラベル領域の共通幅（pt）です。
    static let linkedChartYAxisWidth: CGFloat = 52
    /// グラフの線の太さ（pt）です。
    static let chartLineWidth: CGFloat = 2
    /// グラフの選んだ時刻の縦線の太さ（pt）です。
    static let selectionRuleWidth: CGFloat = 1
    /// グラフの強調する時刻の範囲の塗りの不透明度です。
    static let highlightOpacity: Double = 0.14
    /// 凡例の色見本の幅（pt）です。
    static let legendSwatchWidth: CGFloat = 20
    /// 凡例の色見本の高さ（pt）です。
    static let legendSwatchHeight: CGFloat = 7
    /// 凡例の値なしの色見本の破線の線の長さと隙間です。
    static let legendSwatchDashPattern: [CGFloat] = [3, 2]
    /// 凡例の1項目に確保する最小の幅（pt）です。
    static let legendItemMinWidth: CGFloat = 140
    /// 読み込み中・理由・失敗の表示の最小の高さ（pt）です。
    static let statusMinHeight: CGFloat = 200
    /// 色の段が1つ上がるごとに足す地図の線の太さ（pt）です。
    static let rampWidthIncrement: CGFloat = 0.5
    /// 強調する時刻の範囲の地図の線に足す太さ（pt）です。
    static let emphasizedExtraWidth: CGFloat = 2
}
#endif
