#if os(iOS)
import CoreGraphics

/// iOS ホームに差し込むリアルタイム表示パネルの表示寸法です。
///
/// 余白・角丸の基本値は `DesignSpacingTokens` / `DesignRadiusTokens` を基準とします。
enum IOSLiveTelemetryPanelMetrics {
    /// パネル内の区画どうしの縦方向の間隔です。
    static let sectionSpacing: CGFloat = DesignSpacingTokens.lg
    /// 区画の見出しと中身の間隔です。
    static let sectionContentSpacing: CGFloat = DesignSpacingTokens.md
    /// カードどうしの間隔です。
    static let cardSpacing: CGFloat = DesignSpacingTokens.md

    /// 状態バナーの横方向の内側余白です。
    static let bannerHorizontalPadding: CGFloat = DesignSpacingTokens.lg
    /// 状態バナーの縦方向の内側余白です。
    static let bannerVerticalPadding: CGFloat = DesignSpacingTokens.md
    /// 状態バナーの最小の高さです。
    static let bannerMinHeight: CGFloat = 48
    /// 状態バナーの角丸半径です。
    static let bannerCornerRadius: CGFloat = DesignRadiusTokens.md

    /// 主要値の数値が収まらない時の最小縮小率です。
    static let primaryValueMinimumScale: CGFloat = 0.65
    /// 主要値カードの内側の余白です。
    static let primaryCardPadding: CGFloat = DesignSpacingTokens.lg
    /// 主要値カードの最小の高さです。
    static let primaryCardMinHeight: CGFloat = 124
    /// 主要値カードの角丸半径です。
    static let primaryCardCornerRadius: CGFloat = DesignRadiusTokens.lg

    /// 車種専用区画の内側の余白です。
    static let vehicleSectionPadding: CGFloat = DesignSpacingTokens.lg
    /// 車種専用区画の角丸半径です。
    static let vehicleSectionCornerRadius: CGFloat = DesignRadiusTokens.lg
    /// 車種専用区画の小型カードの最小幅です。
    static let vehicleSectionCardMinWidth: CGFloat = 148

    /// 分類行のアイコン枠の一辺です。
    static let categoryIconSize: CGFloat = 36
    /// 分類行のアイコン枠の角丸半径です。
    static let categoryIconCornerRadius: CGFloat = DesignRadiusTokens.standard
    /// 分類行の横方向の内側余白です。
    static let categoryRowHorizontalPadding: CGFloat = DesignSpacingTokens.lg
    /// 分類行の縦方向の内側余白です。
    static let categoryRowVerticalPadding: CGFloat = DesignSpacingTokens.md
    /// 分類一覧コンテナの角丸半径です。
    static let groupedContainerCornerRadius: CGFloat = DesignRadiusTokens.lg
    /// 分類行区切り線の左側インセットです。
    static let categoryDividerLeadingInset: CGFloat = DesignSpacingTokens.lg + categoryIconSize + DesignSpacingTokens.md

    /// 小型カードの内側の余白です。
    static let compactCardPadding: CGFloat = DesignSpacingTokens.md
    /// 小型カードの最小の高さです。
    static let compactCardMinHeight: CGFloat = 88
    /// 小型カードの角丸半径です。
    static let compactCardCornerRadius: CGFloat = DesignRadiusTokens.md

    /// 分類詳細画面の内側の余白です。
    static let detailPadding: CGFloat = DesignSpacingTokens.margin
}
#endif
