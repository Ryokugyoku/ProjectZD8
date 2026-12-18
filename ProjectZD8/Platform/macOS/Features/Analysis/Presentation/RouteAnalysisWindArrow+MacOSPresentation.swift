#if os(macOS)
import Foundation

/// 走行環境の風向矢印を macOS 地図部品の方向マーカーへ変換します。
extension RouteAnalysisWindArrow {
    /// 風向矢印の配列を macOS 用地図方向マーカーの配列へ変換します。
    ///
    /// 責務: 表示順を保ったまま、座標・風下方向・整形済み風速・VoiceOver 用方位と風向成分情報を `RouteMapDirectionMarker` へ写像します。
    /// - Parameters:
    ///   - arrows: 変換元の風向矢印配列。
    ///   - locale: 風速の数値整形に使う環境ロケール。
    /// - Returns: 汎用地図方向マーカー配列。
    static func directionMarkers(
        from arrows: [RouteAnalysisWindArrow],
        locale: Locale
    ) -> [RouteMapDirectionMarker] {
        arrows.map { arrow in
            RouteMapDirectionMarker(
                id: arrow.id,
                coordinate: arrow.coordinate,
                directionDegrees: arrow.windToDirectionDegrees,
                speedLabel: arrow.formattedWindSpeed(locale: locale),
                accessibilityText: arrow.accessibilityDetailText(locale: locale),
                accessibilityCategoryKey: arrow.windFlowCategoryKey
            )
        }
    }
}
#endif
