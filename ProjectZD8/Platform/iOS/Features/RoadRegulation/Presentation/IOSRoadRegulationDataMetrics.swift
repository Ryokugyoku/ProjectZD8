#if os(iOS)
import CoreGraphics

/// iOSの交通規制データの管理画面に使う表示寸法です。
enum IOSRoadRegulationDataMetrics {
    /// 都道府県の行の中の要素の間隔です。
    static let rowSpacing: CGFloat = DesignSpacingTokens.sm
    /// 都道府県の行の上下の余白です。
    static let rowVerticalPadding: CGFloat = DesignSpacingTokens.xs
    /// 都道府県名と状態の間隔です。
    static let rowTitleSpacing: CGFloat = DesignSpacingTokens.sm
    /// 版の詳細の行同士の間隔です。
    static let detailSpacing: CGFloat = 3
    /// 行のボタン同士の間隔です。
    static let buttonSpacing: CGFloat = DesignSpacingTokens.sm
    /// 状態のバッジの左右の余白です。
    static let badgeHorizontalPadding: CGFloat = DesignSpacingTokens.sm
    /// 状態のバッジの上下の余白です。
    static let badgeVerticalPadding: CGFloat = DesignSpacingTokens.xs
    /// 状態のバッジの背景の不透明度です。
    static let badgeFillOpacity: Double = 0.14
    /// 進み具合の表示の要素の間隔です。
    static let progressSpacing: CGFloat = DesignSpacingTokens.xs
    /// 「更新を確認」の欄の要素の間隔です。
    static let catalogHeaderSpacing: CGFloat = DesignSpacingTokens.sm
    /// 出典の欄の要素の間隔です。
    static let attributionSpacing: CGFloat = DesignSpacingTokens.sm
}
#endif
