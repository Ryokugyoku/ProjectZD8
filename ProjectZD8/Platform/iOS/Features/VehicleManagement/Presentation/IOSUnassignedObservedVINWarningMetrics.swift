#if os(iOS)
import CoreGraphics

/// iOSの未登録車両の警告カードに使う表示寸法です。
enum IOSUnassignedObservedVINWarningMetrics {
    /// カード内の要素間隔です。
    static let spacing: CGFloat = DesignSpacingTokens.md
    /// カード内側の余白です。
    static let padding: CGFloat = DesignSpacingTokens.lg
    /// カードの角丸半径です。
    static let cornerRadius: CGFloat = DesignRadiusTokens.lg
    /// 操作ボタンの最小の高さです。
    static let actionMinHeight: CGFloat = 44
}
#endif
