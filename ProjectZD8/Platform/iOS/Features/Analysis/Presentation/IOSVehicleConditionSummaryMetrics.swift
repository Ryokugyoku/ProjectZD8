#if os(iOS)
import CoreGraphics

/// iPhone の車両コンディション・性能総括画面で使用するレイアウト・境界線・チャートの寸法定数です。
enum IOSVehicleConditionSummaryMetrics {
    /// セクション間の縦方向の間隔です。
    static let sectionSpacing: CGFloat = DesignSpacingTokens.lg
    /// カード内部の要素間の縦方向の間隔です。
    static let cardSpacing: CGFloat = DesignSpacingTokens.md
    /// リスト行や補助ラベル間の縦方向の間隔です。
    static let rowSpacing: CGFloat = DesignSpacingTokens.xs
    /// 指標チップやバッジ同士の横方向の間隔です。
    static let chipSpacing: CGFloat = DesignSpacingTokens.sm
    /// 指標タイル同士の格子間隔です。
    static let tileSpacing: CGFloat = DesignSpacingTokens.sm
    /// 情報層カードの角丸半径です。
    static let cardCornerRadius: CGFloat = DesignRadiusTokens.md
    /// 補助指標タイルの角丸半径です。
    static let tileCornerRadius: CGFloat = DesignRadiusTokens.standard
    /// 小さな補足バッジの角丸半径です。
    static let badgeCornerRadius: CGFloat = DesignRadiusTokens.button
    /// 情報層の 1pt 区切り線の線幅です。
    static let hairlineWidth: CGFloat = 1
    /// トレンド折れ線の線幅です。
    static let chartLineWidth: CGFloat = 2
    /// 注目閾値ガイド線・選択縦線の線幅です。
    static let thresholdRuleWidth: CGFloat = 1.5
    /// セッション横断トレンドチャートの高さです。
    static let trendChartHeight: CGFloat = 220
    /// 車両ヘッダーのアイコン枠サイズです。
    static let iconContainerSize: CGFloat = 40
    /// 空状態・エラー表示カードの最小高さです。
    static let statusMinHeight: CGFloat = 180
    /// 状態アイコンのサイズです。
    static let statusIconSize: CGFloat = 28
    /// バッジ背景の標準不透明度です。
    static let badgeBackgroundOpacity: Double = 0.14
    /// 補助案内枠の薄い背景不透明度です。
    static let tintCardOpacity: Double = 0.08
    /// 1 系統あたり常時表示する主要指標の最大件数です。
    static let maxPrimaryRowsPerSystem = 3
}
#endif
