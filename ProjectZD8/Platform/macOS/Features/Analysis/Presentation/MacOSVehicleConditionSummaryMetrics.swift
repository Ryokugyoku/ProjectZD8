#if os(macOS)
import CoreGraphics

/// macOS 向け「車両コンディション・性能総括 v2」画面の寸法・余白・チャート定数です。
///
/// `MacOSAppShellMetrics.scale` には依存せず、デザインシステムトークンと協調する固定寸法のみを保持します。
enum MacOSVehicleConditionSummaryMetrics {
    /// メインコンテンツ領域の最大幅（pt）です。
    static let mainContentMaxWidth: CGFloat = 1_120
    /// 2 カラム適応グリッドの最小アイテム幅（pt）です。
    static let twoColumnMinItemWidth: CGFloat = 440
    /// サマリー指標タイルの最小幅（pt）です。
    static let summaryTileMinWidth: CGFloat = 160
    /// 系統内メトリクスセルの最小幅（pt）です。
    static let metricTileMinWidth: CGFloat = 190
    /// 環境条件セグメントピッカーの最大幅（pt）です。
    static let filterPickerMaxWidth: CGFloat = 440
    /// 主要 Content Card の角丸半径（pt）です。
    static let cardCornerRadius: CGFloat = 16
    /// グループ化セクションの角丸半径（pt）です。
    static let groupedCornerRadius: CGFloat = 12
    /// セッション横断トレンドチャートの高さ（pt）です。
    static let trendChartHeight: CGFloat = 240
    /// トレンドチャート折れ線の太さ（pt）です。
    static let trendChartLineWidth: CGFloat = 2
    /// トレンドチャートプロット点のシンボルサイズです。
    static let trendChartPointSymbolSize: CGFloat = 48
    /// 注意閾値ガイド線の破線パターンです。
    static let thresholdDashPattern: [CGFloat] = [5, 4]
    /// 乖離注目閾値の既定値です。
    static let deviationThreshold: Double = 1.5
    /// 読込中・エラー・空状態表示の最小高さ（pt）です。
    static let statusMinHeight: CGFloat = 220
    /// 1pt ヘアライン区切り線の太さ（pt）です。
    static let hairlineWidth: CGFloat = 1
}
#endif
