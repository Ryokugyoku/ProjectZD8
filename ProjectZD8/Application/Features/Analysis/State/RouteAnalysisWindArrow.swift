import Foundation
import ZD8Domain

/// 走行環境の地図レイヤー上に配置する風向矢印 1 点分のモデルです。
nonisolated struct RouteAnalysisWindArrow: Identifiable, Equatable, Sendable {
    /// 表示順・一意識別子です。
    let id: Int
    /// 矢印を表示する地理座標です。
    let coordinate: GeoCoordinate
    /// 風が吹いてくる方位（度、0..<360、北=0・時計回り）です。
    let windFromDirectionDegrees: Double
    /// 矢印が指す風下方向（度、0..<360、`(windFrom + 180) mod 360`）です。
    let windToDirectionDegrees: Double
    /// 風速（m/s）です。
    let windSpeedMetersPerSecond: Double
    /// 進行方位に対する向かい風成分（m/s、正=向かい風・負=追い風）です。算出不可時は `nil`。
    let headwindMetersPerSecond: Double?
    /// 進行方位に対する符号付き横風成分（m/s、正=右から・負=左から）です。算出不可時は `nil`。
    let crosswindMetersPerSecond: Double?

    /// 風向矢印を生成します。
    ///
    /// 責務: 風が吹いてくる方位を `0..<360` に正規化し、風下方向を自動算出して保持します。
    /// - Parameters:
    ///   - id: 識別子。
    ///   - coordinate: 配置する座標。
    ///   - windFromDirectionDegrees: 風が吹いてくる方位（度）。
    ///   - windSpeedMetersPerSecond: 風速（m/s）。
    ///   - headwindMetersPerSecond: 向かい風成分（m/s）。
    ///   - crosswindMetersPerSecond: 横風成分（m/s）。
    init(
        id: Int,
        coordinate: GeoCoordinate,
        windFromDirectionDegrees: Double,
        windSpeedMetersPerSecond: Double,
        headwindMetersPerSecond: Double? = nil,
        crosswindMetersPerSecond: Double? = nil
    ) {
        let normalizedFrom = Self.normalizedDegrees(windFromDirectionDegrees)
        self.id = id
        self.coordinate = coordinate
        self.windFromDirectionDegrees = normalizedFrom
        self.windToDirectionDegrees = Self.normalizedDegrees(normalizedFrom + 180.0)
        self.windSpeedMetersPerSecond = windSpeedMetersPerSecond
        self.headwindMetersPerSecond = headwindMetersPerSecond
        self.crosswindMetersPerSecond = crosswindMetersPerSecond
    }

    /// 四捨五入して `0..<360` に正規化した風下方位角（度）を返します。
    ///
    /// 責務: VoiceOver 読み上げ用の整数方位角（360 度時は 0 度）を返します。
    var roundedToDirectionDegrees: Int {
        guard windToDirectionDegrees.isFinite else { return 0 }
        return Int(windToDirectionDegrees.rounded()) % 360
    }

    /// 進行方位に対する風向成分（向かい風・追い風・横風）を表すローカライズキーを返します。
    ///
    /// 責務: 有効な向かい風／追い風成分を優先して分類キーを返し、微小時は横風成分があれば横風キーを返します。
    var windFlowCategoryKey: String? {
        if let headwind = headwindMetersPerSecond, headwind.isFinite {
            if headwind <= -0.05 {
                return "analysis.route.environment.wind_arrow.tailwind"
            }
            if headwind >= 0.05 {
                return "analysis.route.environment.wind_arrow.headwind"
            }
        }
        if let crosswind = crosswindMetersPerSecond, crosswind.isFinite, abs(crosswind) >= 0.05 {
            return "analysis.route.environment.wind_arrow.crosswind"
        }
        return nil
    }

    /// 風速を現在ロケールの `m/s` 表記へ整形します。
    ///
    /// 責務: 有限な風速値を小数点以下 1 桁の `m/s` 文字列へ整形し、非有限時は `nil` を返します。
    /// - Parameter locale: 数値整形に使うロケール。
    /// - Returns: 整形済み風速文字列（例: `"6.2 m/s"`）、または `nil`。
    func formattedWindSpeed(locale: Locale) -> String? {
        guard windSpeedMetersPerSecond.isFinite else { return nil }
        let number = windSpeedMetersPerSecond.formatted(
            .number.precision(.fractionLength(1)).locale(locale)
        )
        return "\(number) m/s"
    }

    /// 風速と方位角を組み合わせた VoiceOver 補助説明文を生成します。
    ///
    /// 責務: 整形済み風速（取得時）と風下方位角（`°`）を結合した読み上げ用テキストを返します。
    /// - Parameter locale: 風速の数値整形に使うロケール。
    /// - Returns: 風速・方位角を含むアクセシビリティ補助文字列。
    func accessibilityDetailText(locale: Locale) -> String {
        let bearingText = "\(roundedToDirectionDegrees)°"
        guard let speedText = formattedWindSpeed(locale: locale) else {
            return bearingText
        }
        return "\(speedText), \(bearingText)"
    }

    /// 角度を `0..<360` の範囲へ正規化します。
    ///
    /// 責務: 負値や 360 度以上の角度を地図回転・矢印向き用に正規化します。
    /// - Parameter degrees: 入力角度（度）。
    /// - Returns: `0..<360` に正規化された角度（非有限時は `0`）。
    private static func normalizedDegrees(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0 }
        let remainder = degrees.truncatingRemainder(dividingBy: 360.0)
        let wrapped = remainder < 0 ? remainder + 360.0 : remainder
        return wrapped >= 360.0 ? 0 : wrapped
    }
}
