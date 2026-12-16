import SwiftUI

/// 角丸半径と連続角丸スタイルを集約したトークン群です。
enum DesignRadiusTokens {
    /// 小角丸（4pt）です。
    nonisolated static let sm: CGFloat = 4
    /// 標準角丸（8pt）です。Stitch Design System の `default` 値に対応します。
    nonisolated static let standard: CGFloat = 8
    /// ボタン向けの角丸（10pt）です。
    nonisolated static let button: CGFloat = 10
    /// 中角丸（12pt）です。カード等の標準角丸として用います。
    nonisolated static let md: CGFloat = 12
    /// 大角丸（16pt）です。グループ化コンテナ等で用います。
    nonisolated static let lg: CGFloat = 16
    /// Liquid Glass ピル操作面向けの角丸（22pt）です。
    nonisolated static let glassPill: CGFloat = 22
    /// 特大角丸（24pt）です。
    nonisolated static let xl: CGFloat = 24
    /// カプセル形状用の最大角丸（9999pt）です。
    nonisolated static let capsule: CGFloat = 9999
    /// 全角丸形状で統一使用する連続角丸スタイルです。
    nonisolated static let cornerStyle: RoundedCornerStyle = .continuous

    /// 指定した角丸半径から連続角丸の `RoundedRectangle` を生成します。
    ///
    /// 責務: `cornerStyle`（`.continuous`）を適用した `RoundedRectangle` を生成して返します。
    /// - Parameter radius: 角丸半径（pt）。
    /// - Returns: 連続角丸スタイルの `RoundedRectangle`。
    nonisolated static func shape(_ radius: CGFloat) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: radius, style: cornerStyle)
    }
}
