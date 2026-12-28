#if os(iOS)
import CoreGraphics

/// iOSの記録開始方法の選択画面に使う表示寸法です。
enum IOSAutomaticRecordingChoiceMetrics {
    /// 画面要素の縦方向の間隔です。
    static let sectionSpacing: CGFloat = DesignSpacingTokens.xl
    /// 選択肢どうしの間隔です。
    static let optionSpacing: CGFloat = DesignSpacingTokens.md
    /// 画面左右の余白です。
    static let horizontalPadding: CGFloat = DesignSpacingTokens.lg
    /// 画面上端の余白です。
    static let topPadding: CGFloat = DesignSpacingTokens.xl
    /// 画面下端の余白です。
    static let bottomPadding: CGFloat = DesignSpacingTokens.xl
    /// 見出しのアイコン・タイトル・説明の間隔です。
    static let headingSpacing: CGFloat = DesignSpacingTokens.md
    /// 見出しアイコン枠の一辺です。
    static let heroIconSize: CGFloat = 68
    /// 見出しアイコン枠の角丸半径です。
    static let heroIconCornerRadius: CGFloat = DesignRadiusTokens.lg
    /// 見出しアイコンの大きさです。
    static let heroIconFontSize: CGFloat = 28
    /// 見出しアイコン枠の背景の不透明度です。
    static let heroIconFillOpacity: Double = 0.12
    /// 選択肢ボタンの内側の余白です。
    static let optionPadding: CGFloat = DesignSpacingTokens.lg
    /// 選択肢ボタンの角丸半径です。
    static let optionCornerRadius: CGFloat = DesignRadiusTokens.lg
    /// 選択肢ボタン内のアイコン枠の一辺です。
    static let optionIconSize: CGFloat = 44
    /// 選択肢ボタンの最小の高さです。
    static let optionMinHeight: CGFloat = 72
    /// 選択肢ボタン内のアイコンと文言の間隔です。
    static let optionContentSpacing: CGFloat = DesignSpacingTokens.md
    /// 選択肢ボタンのアイコンの大きさです。
    static let optionIconFontSize: CGFloat = 18
    /// 選択肢ボタンのアイコン枠の背景の不透明度です。
    static let optionIconFillOpacity: Double = 0.12
    /// 選択肢ボタンの名称と説明の間隔です。
    static let optionTextSpacing: CGFloat = DesignSpacingTokens.xs
    /// 選択肢ボタンの矢印の前に空ける最小の幅です。
    static let optionSpacerMinLength: CGFloat = DesignSpacingTokens.xs
    /// セクション見出しと配下カード群の間隔です。
    static let sectionHeaderSpacing: CGFloat = DesignSpacingTokens.sm
    /// GPS 走行ルート設定カード内側の余白です。
    static let routeCardPadding: CGFloat = DesignSpacingTokens.lg
    /// GPS 走行ルート設定カードの角丸半径です。
    static let routeCardCornerRadius: CGFloat = DesignRadiusTokens.lg
    /// GPS 走行ルート設定カード内の要素間隔です。
    static let routeCardSpacing: CGFloat = DesignSpacingTokens.md
    /// GPS 走行ルートアイコンバッジの一辺です。
    static let routeIconSize: CGFloat = 32
    /// GPS 走行ルートアイコンバッジの角丸半径です。
    static let routeIconCornerRadius: CGFloat = DesignRadiusTokens.standard
    /// GPS 走行ルートアイコンのフォントサイズです。
    static let routeIconFontSize: CGFloat = 15
    /// GPS 走行ルートアイコン背景の不透明度です。
    static let routeIconFillOpacity: Double = 0.12
    /// GPS 走行ルートカードのタイトルと説明の間隔です。
    static let routeTextSpacing: CGFloat = DesignSpacingTokens.xs
}
#endif
