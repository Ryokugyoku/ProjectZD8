#if os(iOS)
import CoreGraphics

/// iOSの車両不明ログの警告と紐付け画面の寸法です。
enum IOSVehicleUnknownSessionMetrics {
    /// 警告の要素間の間隔です。
    static let spacing: CGFloat = DesignSpacingTokens.md
    /// 警告の内側の余白です。
    static let padding: CGFloat = DesignSpacingTokens.lg
    /// 主要操作のボタンの最小の高さです。
    static let actionMinHeight: CGFloat = 44
    /// 紐付け画面の行の要素間の間隔です。
    static let rowSpacing: CGFloat = DesignSpacingTokens.xs
}
#endif
