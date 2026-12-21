import Foundation
import ZD8Domain

/// 地図部品 `RouteMapView` に配置する汎用の方向矢印マーカーです。
///
/// 特定の機能ドメイン知識を持たず、地理座標・回転角・任意の速度文字列・アクセシビリティ説明のみを保持します。
nonisolated struct RouteMapDirectionMarker: Identifiable, Equatable, Sendable {
    /// 一意な識別子（表示順）です。
    let id: Int
    /// 矢印を配置する地理座標です。
    let coordinate: GeoCoordinate
    /// 矢印の向き（度、0..<360、北=0・時計回り）です。
    let directionDegrees: Double
    /// 矢印近傍に表示するコンパクトな速度ラベル（例: `"6.2 m/s"`）です。不要時は `nil` です。
    let speedLabel: String?
    /// 支援技術向けの補足分類ローカライズキーです。不要時は `nil` です。
    let accessibilityCategoryKey: String?
    /// 支援技術向けの読み上げ説明文です。不要時は `nil` です。
    let accessibilityText: String?

    /// 汎用の方向矢印マーカーを生成します。
    ///
    /// 責務: 向き角度を `0..<360` へ正規化し、座標と任意の補助ラベルを保持します。
    /// - Parameters:
    ///   - id: マーカー識別子。
    ///   - coordinate: 配置する地理座標。
    ///   - directionDegrees: 矢印の向き（度、北=0・時計回り）。
    ///   - speedLabel: 任意の速度ラベル文字列。
    ///   - accessibilityText: 任意のアクセシビリティ説明文。
    ///   - accessibilityCategoryKey: 任意のアクセシビリティ分類ローカライズキー。
    init(
        id: Int,
        coordinate: GeoCoordinate,
        directionDegrees: Double,
        speedLabel: String? = nil,
        accessibilityText: String? = nil,
        accessibilityCategoryKey: String? = nil
    ) {
        self.id = id
        self.coordinate = coordinate
        self.directionDegrees = Self.normalizedDegrees(directionDegrees)
        self.speedLabel = speedLabel
        self.accessibilityText = accessibilityText
        self.accessibilityCategoryKey = accessibilityCategoryKey
    }

    /// 角度を `0..<360` の範囲へ正規化します。
    ///
    /// 責務: 負値や 360 度以上の値および非有限値を地図回転用の安全範囲へ変換します。
    /// - Parameter degrees: 入力角度（度）。
    /// - Returns: `0..<360` に正規化された角度（非有限時は `0`）。
    private static func normalizedDegrees(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0 }
        let remainder = degrees.truncatingRemainder(dividingBy: 360.0)
        let wrapped = remainder < 0 ? remainder + 360.0 : remainder
        return wrapped >= 360.0 ? 0 : wrapped
    }
}
