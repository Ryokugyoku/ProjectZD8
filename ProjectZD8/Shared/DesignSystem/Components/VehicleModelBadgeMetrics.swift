import CoreGraphics

/// `VehicleModelBadge` の直径に応じたフォントサイズ・枠線・影の寸法を算出する純粋モデルです。
///
/// SwiftUI へ依存せず `CoreGraphics` のみで比例計算と下限クランプを行うため、単体テストで直接検証できます。
nonisolated struct VehicleModelBadgeMetrics: Equatable, Sendable {
    /// 既定のバッジ直径（pt）です。
    static let defaultSize: CGFloat = 38
    /// 極小値・不正値入力時に保証する最小バッジ直径（pt）です。
    static let minimumSize: CGFloat = 16
    /// 既定直径時のフォントサイズ（pt）です。
    static let baseFontSize: CGFloat = 9
    /// 既定直径時の枠線幅（pt）です。
    static let baseBorderWidth: CGFloat = 1.5
    /// 既定直径時の影半径（pt）です。
    static let baseShadowRadius: CGFloat = 7
    /// 既定直径時の影Yオフセット（pt）です。
    static let baseShadowYOffset: CGFloat = 3

    /// 正規化後のバッジ直径（pt）です。
    let diameter: CGFloat
    /// 直径に比例した型式テキストのフォントサイズ（pt）です。
    let fontSize: CGFloat
    /// 直径に比例した外周枠線の太さ（pt）です。
    let borderWidth: CGFloat
    /// 直径に比例した影のぼかし半径（pt）です。
    let shadowRadius: CGFloat
    /// 直径に比例した影の垂直オフセット（pt）です。
    let shadowYOffset: CGFloat

    /// 指定された直径に基づいて各描画寸法を比例計算します。
    ///
    /// 責務: 負値・0・非有限値を最小直径へクランプした上で、既定直径 38pt との比率から各寸法を算出します。
    /// - Parameter size: 希望する円形バッジの直径（pt）。既定値は `defaultSize`（38pt）。
    init(size: CGFloat = Self.defaultSize) {
        let sanitizedDiameter = Self.sanitizedDiameter(for: size)
        let scale = sanitizedDiameter / Self.defaultSize
        self.diameter = sanitizedDiameter
        self.fontSize = Self.baseFontSize * scale
        self.borderWidth = Self.baseBorderWidth * scale
        self.shadowRadius = Self.baseShadowRadius * scale
        self.shadowYOffset = Self.baseShadowYOffset * scale
    }

    /// 指定された直径に対応する寸法メトリクスを返します。
    ///
    /// 責務: バッジ直径から算出した `VehicleModelBadgeMetrics` インスタンスを生成して返却します。
    /// - Parameter size: 円形バッジの直径（pt）。
    /// - Returns: 算出済みの描画寸法セット。
    static func metrics(for size: CGFloat) -> VehicleModelBadgeMetrics {
        VehicleModelBadgeMetrics(size: size)
    }

    /// 入力された直径を安全な下限以上の有限値へ正規化します。
    ///
    /// 責務: 非有限値（`NaN`・無限大）および最小直径未満の値を `minimumSize` へクランプします。
    /// - Parameter size: 入力直径（pt）。
    /// - Returns: `minimumSize` 以上の有限値。
    private static func sanitizedDiameter(for size: CGFloat) -> CGFloat {
        guard size.isFinite else { return Self.minimumSize }
        return max(Self.minimumSize, size)
    }
}
