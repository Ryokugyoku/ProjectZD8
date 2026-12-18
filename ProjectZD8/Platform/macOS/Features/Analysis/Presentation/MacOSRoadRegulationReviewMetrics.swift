#if os(macOS)
import CoreGraphics

/// macOS の解析画面の「交通規制との照合」セクション（Inspector 内配置を含む）の固定寸法定数です。
enum MacOSRoadRegulationReviewMetrics {
    /// まとめタイルの列数です（300pt の Inspector 幅に合わせた 2 列構成）。
    static let summaryColumns = 2
    /// 色見本の直径（pt）です。
    static let swatchSize: CGFloat = 10
    /// 状態の表示の最小の高さ（pt）です。
    static let statusMinHeight: CGFloat = 120
    /// 行の枠線の太さ（pt）です。
    static let borderWidth: CGFloat = 1
    /// 選ばれている行の枠線の太さ（pt）です。
    static let selectedBorderWidth: CGFloat = 2
}
#endif
