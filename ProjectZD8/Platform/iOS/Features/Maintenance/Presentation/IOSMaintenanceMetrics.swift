#if os(iOS)
import CoreGraphics

/// iPhone の整備画面(一覧・記録の始め方・入力・部品別履歴)の寸法です。
enum IOSMaintenanceMetrics {
    /// 一覧の画面端の余白です。
    static let screenPadding: CGFloat = 16
    /// 一覧の要素どうしの縦の間隔です。
    static let sectionSpacing: CGFloat = 16
    /// カードの内側の余白です。
    static let cardPadding: CGFloat = 16
    /// カードの角の半径です。
    static let cardCornerRadius: CGFloat = 20
    /// カードの中の要素の縦の間隔です。
    static let cardSpacing: CGFloat = 6
    /// 記録カードの左のアイコンの一辺です。
    static let recordIconSize: CGFloat = 42
    /// 記録カードの左のアイコンの角の半径です。
    static let recordIconCornerRadius: CGFloat = 12
    /// 記録カードの要素の横の間隔です。
    static let recordRowSpacing: CGFloat = 14
    /// 画面下の「記録する」ボタンの最小の高さです。
    static let createButtonHeight: CGFloat = 54
    /// 画面下の「記録する」ボタンの周りの余白です。
    static let createButtonInset: CGFloat = 12
    /// 絞り込みのチップどうしの横の間隔です。
    static let chipSpacing: CGFloat = 8
    /// メンテナンス状況の行の高さの下限です。
    static let dueRowMinHeight: CGFloat = 44
    /// メンテナンス状況の段階を示す丸の直径です。
    static let dueIndicatorSize: CGFloat = 10
    /// 写真のサムネイルの幅です。
    static let photoThumbnailWidth: CGFloat = 112
    /// 写真のサムネイルの高さです。
    static let photoThumbnailHeight: CGFloat = 84
    /// 写真のサムネイルの角の半径です。
    static let photoThumbnailCornerRadius: CGFloat = 12
    /// 画像を取得できていない写真の説明文の余白です。
    static let photoUnavailablePadding: CGFloat = 4
    /// 写真の説明欄を含む1枚分の縦の間隔です。
    static let photoItemSpacing: CGFloat = 6
    /// 入力欄グループの見出しと欄の縦の間隔です。
    static let fieldGroupSpacing: CGFloat = 10
    /// 数値欄の単位の最小の幅です。
    static let unitMinWidth: CGFloat = 36
    /// 締結証跡の枠の内側の余白です。
    static let evidencePadding: CGFloat = 10
    /// 締結証跡の枠の角の半径です。
    static let evidenceCornerRadius: CGFloat = 12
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
    /// 未修理の印を押せる範囲の一辺です。
    static let diagramMarkerTapSize: CGFloat = 36
    /// 同じ場所に複数の印がある時の、印どうしのずらし幅です。
    static let diagramMarkerStep: CGFloat = 10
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
