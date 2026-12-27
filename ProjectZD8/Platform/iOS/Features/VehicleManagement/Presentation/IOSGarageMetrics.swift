#if os(iOS)
import CoreGraphics

/// iOS ガレージ画面および車両カードで使用する表示寸法定数です。
enum IOSGarageMetrics {
    /// 右上車両操作メニューボタンの最小タップ領域サイズです（Apple HIG 44×44pt 準拠）。
    static let actionMenuMinTapSize: CGFloat = 44
}
#endif
