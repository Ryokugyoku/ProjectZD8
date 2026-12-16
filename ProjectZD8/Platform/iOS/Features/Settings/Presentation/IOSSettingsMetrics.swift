#if os(iOS)
import CoreGraphics

/// iOS設定画面のアニメーション時間およびバッジ・行の基準寸法です。
enum IOSSettingsMetrics {
    /// 設定行左端に配置するカラーバッジの一辺（pt）です。
    static let iconBadgeSize: CGFloat = 28

    /// 設定行左端のカラーバッジ内シンボルサイズ（pt）です。
    static let iconBadgeSymbolSize: CGFloat = 14

    /// アダプター行および選択行の最小高さ（pt）です。
    static let rowMinHeight: CGFloat = 44

    /// 外観モードボタンの最小高さ（pt）です。
    static let appearanceButtonMinHeight: CGFloat = 56

    /// 外観モードボタン名の最小縮小率です。
    static let appearanceTitleMinimumScaleFactor: CGFloat = 0.72

    /// 役割バッジの文字サイズ（pt）です。
    static let adapterBadgeFontSize: CGFloat = 10

    /// ステータス表示の小さなインジケータドットの直径（pt）です。
    static let statusDotSize: CGFloat = 6

    /// 注目要求でアダプター設定行へスクロールするアニメーションの時間（秒）です。
    static let attentionScrollDuration: Double = 0.26

    /// アダプター設定行を振動させるアニメーションの時間（秒）です。
    static let attentionShakeDuration: Double = 0.56

    /// アダプター設定行の振動の振れ幅（pt）です。
    static let attentionShakeAmplitude: CGFloat = 8
}
#endif
