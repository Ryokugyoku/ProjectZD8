#if os(macOS)
import CoreGraphics

/// macOS の交通規制データ管理シートで用いる固定レイアウト寸法定数です。
enum MacOSRoadRegulationDataMetrics {
    /// シートの最小の幅です。
    static let sheetMinWidth: CGFloat = 580
    /// シートの望ましい幅です。
    static let sheetIdealWidth: CGFloat = 680
    /// シートの最大の幅です。
    static let sheetMaxWidth: CGFloat = 860
    /// シートの最小の高さです。
    static let sheetMinHeight: CGFloat = 480
    /// シートの望ましい高さです。
    static let sheetIdealHeight: CGFloat = 680
    /// シートの最大の高さです。
    static let sheetMaxHeight: CGFloat = 840
    /// シートの見出しのアイコン枠の一辺です。
    static let headerIconSize: CGFloat = 40
}
#endif
