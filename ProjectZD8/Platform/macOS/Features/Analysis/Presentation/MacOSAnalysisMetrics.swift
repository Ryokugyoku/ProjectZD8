#if os(macOS)
import CoreGraphics

/// macOS 向け「全体解析ハブ」および 5 系統詳細画面で共有するレイアウト・グラフ寸法定数です。
enum MacOSAnalysisMetrics {
    /// メインコンテンツ領域の最大幅（pt）です。
    static let pageMaxWidth: CGFloat = 1_040
    /// ページ外周の水平パディング（pt）です。
    static let horizontalPadding: CGFloat = DesignSpacingTokens.xl
    /// セクション間の縦方向スペーシング（pt）です。
    static let sectionSpacing: CGFloat = DesignSpacingTokens.lg
    /// カード内側の標準パディング（pt）です。
    static let cardPadding: CGFloat = DesignSpacingTokens.lg
    /// カードの連続角丸半径（pt）です。
    static let cardCornerRadius: CGFloat = DesignRadiusTokens.lg
    /// グループ化セクションの連続角丸半径（pt）です。
    static let groupedCornerRadius: CGFloat = DesignRadiusTokens.md
    /// 標準グラフの高さ（pt）です。
    static let chartHeight: CGFloat = 220
    /// コンパクトグラフの高さ（pt）です。
    static let compactChartHeight: CGFloat = 160
    /// 算出根拠 `ⓘ` ボタンの一辺サイズ（pt）です。
    static let inspectorButtonSize: CGFloat = 28
    /// ハブ中央の観察安定指標ゲージ直径（pt）です。
    static let hubGaugeDiameter: CGFloat = 120
    /// ハブ中央ゲージの線幅（pt）です。
    static let hubGaugeLineWidth: CGFloat = 12
    /// グリッド要素間のガター幅（pt）です。
    static let gridSpacing: CGFloat = DesignSpacingTokens.gutter
    /// Bento グリッドの 1 カード最小幅（pt）です。
    static let bentoMinCardWidth: CGFloat = 280
    /// 指標タイルの最小幅（pt）です。
    static let metricTileMinWidth: CGFloat = 170
    /// 読込中・空状態・エラー状態カードの最小高さ（pt）です。
    static let statusMinHeight: CGFloat = 220
    /// 設定編集シートの最小幅（pt）です。
    static let sheetMinWidth: CGFloat = 460
    /// 設定編集シートの最小高さ（pt）です。
    static let sheetMinHeight: CGFloat = 380
    /// ドライブトレインプロフィール編集シートの最小幅（pt）です。
    static let drivetrainProfileSheetMinWidth: CGFloat = 460
    /// ドライブトレインプロフィール編集シートの標準幅（pt）です。
    static let drivetrainProfileSheetIdealWidth: CGFloat = 520
    /// ドライブトレインプロフィール編集シートの最大幅（pt）です。
    static let drivetrainProfileSheetMaxWidth: CGFloat = 680
    /// ドライブトレインプロフィール編集シートの最小高さ（pt）です。
    static let drivetrainProfileSheetMinHeight: CGFloat = 420
    /// ドライブトレインプロフィール編集シートの標準高さ（pt）です。
    static let drivetrainProfileSheetIdealHeight: CGFloat = 540
    /// ドライブトレインプロフィール編集シートの最大高さ（pt）です。
    static let drivetrainProfileSheetMaxHeight: CGFloat = 720
}
#endif
