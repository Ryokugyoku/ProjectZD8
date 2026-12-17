#if os(iOS)
import CoreGraphics

/// iOS ホーム画面の表示寸法です。
///
/// 余白・角丸の基本値は `DesignSpacingTokens` / `DesignRadiusTokens` を基準とします。
enum IOSHomeMetrics {
    /// 画面要素どうしの縦方向の間隔です。
    static let sectionSpacing: CGFloat = DesignSpacingTokens.lg
    /// 通常の文字サイズでの画面左右の余白です。
    static let horizontalPadding: CGFloat = DesignSpacingTokens.margin
    /// アクセシビリティ用の大きな文字サイズでの画面左右の余白です。
    static let accessibilityHorizontalPadding: CGFloat = DesignSpacingTokens.md
    /// 画面上端の余白です。
    static let topPadding: CGFloat = DesignSpacingTokens.sm
    /// 画面下端の余白です。
    static let bottomPadding: CGFloat = DesignSpacingTokens.xl

    /// コンパクトなブランドタイルの表示寸法です。
    static let brandMarkSize: CGFloat = 34

    /// カード内側の余白です。
    static let cardPadding: CGFloat = DesignSpacingTokens.lg
    /// カードの角丸半径です。
    static let cardCornerRadius: CGFloat = DesignRadiusTokens.lg

    /// アダプターの記号枠の一辺です。
    static let adapterSymbolSize: CGFloat = 56
    /// アダプターの記号枠の角丸半径です。
    static let adapterSymbolCornerRadius: CGFloat = DesignRadiusTokens.md

    /// セッションバナー内の車両アイコン枠の一辺です。
    static let sessionVehicleBadgeSize: CGFloat = 44
    /// セッションバナー内の車両アイコン枠の角丸半径です。
    static let sessionVehicleBadgeCornerRadius: CGFloat = DesignRadiusTokens.md
    /// 接続ステータスドットの直径です。
    static let statusDotSize: CGFloat = 8
    /// 記録中インジケーターの直径です。
    static let recordingIndicatorSize: CGFloat = 8
}
#endif
