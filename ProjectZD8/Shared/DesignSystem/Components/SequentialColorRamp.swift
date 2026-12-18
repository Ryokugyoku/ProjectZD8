import SwiftUI

/// シアン濃淡からティールを経てピークオレンジへ至る5段の連続色です。機能の知識を持たない汎用の色の段階です。
enum SequentialColorRamp {
    /// 段の数です。
    static let stepCount = 5

    /// 淡いシアンからティールを経てオレンジ（`#FF9500`）に至る5段の色です。
    private static let steps: [Color] = [
        Color(.sRGB, red: 0x8C / 255.0, green: 0xE0 / 255.0, blue: 0xEE / 255.0, opacity: 1.0),
        Color(.sRGB, red: 0x22 / 255.0, green: 0xC3 / 255.0, blue: 0xDF / 255.0, opacity: 1.0),
        Color(.sRGB, red: 0x00 / 255.0, green: 0x8B / 255.0, blue: 0x9A / 255.0, opacity: 1.0),
        Color(.sRGB, red: 0xE8 / 255.0, green: 0x9B / 255.0, blue: 0x2D / 255.0, opacity: 1.0),
        DesignColorTokens.warningPeakOrange
    ]

    /// 段の番号に対応する色を返します。
    ///
    /// 責務: 0〜4の段の番号を色へ引き、範囲外の番号は端の色へ切り詰めます。
    /// - Parameter step: 段の番号。小さいほど低い値のシアン系、大きいほど高い値のオレンジ系です。
    /// - Returns: 段の色。
    static func color(step: Int) -> Color {
        steps[min(max(step, 0), stepCount - 1)]
    }
}
