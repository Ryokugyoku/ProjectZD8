#if os(iOS)
import CoreGraphics

/// iPhone の整備画面（写真サムネイル・数値欄・図形比率など領域固有の寸法）です。
enum IOSMaintenanceMetrics {
    /// 記録カードのアイコン枠の一辺です。
    static let recordIconSize: CGFloat = 40
    /// メンテナンス状況の行の高さの下限です。
    static let dueRowMinHeight: CGFloat = 44
    /// メンテナンス状況の段階を示す丸の直径です。
    static let dueIndicatorSize: CGFloat = 10
    /// 写真のサムネイルの幅です。
    static let photoThumbnailWidth: CGFloat = 112
    /// 写真のサムネイルの高さです。
    static let photoThumbnailHeight: CGFloat = 84
    /// 一覧行に表示する小さな写真サムネイルの一辺です。
    static let listPhotoThumbnailSize: CGFloat = 44
    /// 数値欄の単位の最小の幅です。
    static let unitMinWidth: CGFloat = 36
    /// チェックリストの✓ボタンの一辺です。
    static let checkButtonSize: CGFloat = 44
    /// 段階締めの数値欄の幅です。
    static let stepValueWidth: CGFloat = 88
    /// 傷の車の図の幅と高さの比(幅 / 高さ)です。
    static let diagramAspectRatio: CGFloat = 0.62
    /// 傷の車の図の最大の幅です。
    static let diagramMaxWidth: CGFloat = 240
    /// 車の図の領域の角の半径です。
    static let diagramRegionCornerRadius: CGFloat = 4
    /// 車の図の車体の輪郭の角の半径です。
    static let diagramBodyCornerRadius: CGFloat = 36
    /// 車の図の車体の輪郭の左端(図の幅に対する割合)です。
    static let diagramBodyX: CGFloat = 0.15
    /// 車の図の車体の輪郭の幅(図の幅に対する割合)です。
    static let diagramBodyWidth: CGFloat = 0.7
    /// 未修理の印の点の直径です。
    static let diagramMarkerSize: CGFloat = 14
    /// 未修理の印を押せる範囲の一辺です（Apple HIG 推奨 44pt）。
    static let diagramMarkerTapSize: CGFloat = 44
    /// 重複マーカー件数バッジの最小サイズです。
    static let diagramMarkerBadgeSize: CGFloat = 16
    /// 重複マーカー件数バッジの中心からのオフセットです。
    static let diagramMarkerBadgeOffset: CGFloat = 8
    /// 傷の種類チップの最小の幅です。
    static let damageChipMinWidth: CGFloat = 104
    /// 傷の記録でカメラを開く大きなボタンの高さです。
    static let damageCameraButtonHeight: CGFloat = 56
    /// 傷の欄で、単位などを添える文字の最小の幅です。
    static let damageUnitMinWidth: CGFloat = 28
    /// メモ欄の行数の範囲です。
    static let notesLineRange: ClosedRange<Int> = 3...8
}
#endif
