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
    /// メモ欄の行数の範囲です。
    static let notesLineRange: ClosedRange<Int> = 3...8
}
#endif
