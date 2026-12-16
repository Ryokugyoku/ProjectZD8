import CoreGraphics

/// レイアウト余白と間隔の基準トークン群です。
///
/// Stitch Design System の 4pt グリッド基準に沿った間隔値を提供します。
enum DesignSpacingTokens {
    /// 最小間隔（4pt）です。
    nonisolated static let xs: CGFloat = 4
    /// 小間隔（8pt）です。
    nonisolated static let sm: CGFloat = 8
    /// 標準の中間隔（12pt）です。
    nonisolated static let md: CGFloat = 12
    /// 大間隔（16pt）です。
    nonisolated static let lg: CGFloat = 16
    /// 特大間隔（24pt）です。
    nonisolated static let xl: CGFloat = 24
    /// グリッド・要素列間のガター幅（16pt）です。
    nonisolated static let gutter: CGFloat = 16
    /// 画面外周の基本マージン（16pt）です。
    nonisolated static let margin: CGFloat = 16
}
