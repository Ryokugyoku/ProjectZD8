#if os(iOS)
import CoreGraphics

/// iPhone の解析ワークスペース画面群（ハブ＋5 詳細画面）で共通使用するレイアウト・チャート・操作領域の寸法定数です。
enum IOSAnalysisMetrics {
    /// 画面左右の基本余白です。
    static let horizontalPadding: CGFloat = DesignSpacingTokens.margin
    /// セクション間の縦方向の間隔です。
    static let sectionSpacing: CGFloat = DesignSpacingTokens.lg
    /// カード内側の標準余白です。
    static let cardPadding: CGFloat = DesignSpacingTokens.lg
    /// カード内部の要素間スペースです。
    static let cardSpacing: CGFloat = DesignSpacingTokens.md
    /// 情報層カードの連続角丸半径です。
    static let cardCornerRadius: CGFloat = DesignRadiusTokens.lg
    /// 補助タイルの連続角丸半径です。
    static let tileCornerRadius: CGFloat = DesignRadiusTokens.standard
    /// 標準チャートの高さです。
    static let chartHeight: CGFloat = 200
    /// コンパクト表示用チャートの高さです。
    static let compactChartHeight: CGFloat = 150
    /// 算出根拠 `ⓘ` ボタンの最小タップ領域サイズです（44×44pt）。
    static let inspectorButtonSize: CGFloat = 44
    /// ハブ中央の観察安定指標リングゲージ直径です。
    static let hubGaugeDiameter: CGFloat = 104
    /// ハブリングゲージの線幅です。
    static let hubGaugeLineWidth: CGFloat = 10
    /// Bento グリッドおよび指標タイル間の間隔です。
    static let gridSpacing: CGFloat = DesignSpacingTokens.sm
    /// バッジ背景の標準不透明度です。
    static let badgeBackgroundOpacity: Double = 0.14
    /// 空状態カードの最小高さです。
    static let statusMinHeight: CGFloat = 160
}
#endif
