#if os(macOS)
import CoreGraphics

/// macOS のアダプター選択・接続情報確認モーダルシートで用いる固定レイアウト寸法定数です。
enum MacOSAdapterModalMetrics {
    /// アダプター選択シートの最小の幅です。
    static let selectionMinWidth: CGFloat = 520
    /// アダプター選択シートの望ましい幅です。
    static let selectionIdealWidth: CGFloat = 600
    /// アダプター選択シートの最大の幅です。
    static let selectionMaxWidth: CGFloat = 760
    /// アダプター選択シートの最小の高さです。
    static let selectionMinHeight: CGFloat = 460
    /// アダプター選択シートの望ましい高さです。
    static let selectionIdealHeight: CGFloat = 540
    /// アダプター選択シートの最大の高さです。
    static let selectionMaxHeight: CGFloat = 760

    /// 接続情報詳細シートの最小の幅です。
    static let detailMinWidth: CGFloat = 460
    /// 接続情報詳細シートの望ましい幅です。
    static let detailIdealWidth: CGFloat = 520
    /// 接続情報詳細シートの最大の幅です。
    static let detailMaxWidth: CGFloat = 680
    /// 接続情報詳細シートの最小の高さです。
    static let detailMinHeight: CGFloat = 380
    /// 接続情報詳細シートの望ましい高さです。
    static let detailIdealHeight: CGFloat = 440
    /// 接続情報詳細シートの最大の高さです。
    static let detailMaxHeight: CGFloat = 640

    /// シート見出しのアイコン枠の一辺です。
    static let headerIconSize: CGFloat = 40
    /// 候補行アイコン枠の一辺です。
    static let candidateIconSize: CGFloat = 36
    /// 接続情報行の項目名列幅です。
    static let detailLabelWidth: CGFloat = 120
}
#endif
