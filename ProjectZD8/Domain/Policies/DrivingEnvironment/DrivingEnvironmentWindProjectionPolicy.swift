import Foundation

/// 車両の進行方位と気象風向・風速から、向かい風／追い風および横風成分を算出するポリシーです。
nonisolated public struct DrivingEnvironmentWindProjectionPolicy: Sendable {
    /// 角度比較に使用する距離・方位計算器。
    private let distanceCalculator = GeoDistanceCalculator()

    /// 風向投影ポリシーを生成します。
    ///
    /// 責務: 状態を持たない純粋計算ポリシーを構築します。
    public init() {}

    /// 進行方位・風速・風向から風向投影結果を算出します。
    ///
    /// 責務: 入力がすべて有効範囲内（方位 `0..<360`、風速 `>= 0` かつ有限）の場合のみ投影成分を返し、
    /// いずれかが欠損または範囲外の場合は `0` に丸めず `nil` を返します。
    /// - Parameters:
    ///   - headingDegrees: 車両の進行方位（度、0..<360）。
    ///   - windSpeedMetersPerSecond: 風速（m/s、0 以上）。
    ///   - windDirectionDegrees: 風向（風が吹いてくる方位・度、0..<360）。
    /// - Returns: 算出した風向投影結果。入力不足・不正時は `nil`。
    public func project(
        headingDegrees: Double?,
        windSpeedMetersPerSecond: Double?,
        windDirectionDegrees: Double?
    ) -> DrivingEnvironmentWindProjection? {
        guard let heading = Self.validAngle(headingDegrees),
              let windDirection = Self.validAngle(windDirectionDegrees),
              let windSpeed = Self.validWindSpeed(windSpeedMetersPerSecond)
        else { return nil }

        let deltaRadians = (windDirection - heading) * Double.pi / 180.0
        let headwind = windSpeed * cos(deltaRadians)
        let crosswind = windSpeed * sin(deltaRadians)
        let relativeAngle = distanceCalculator.angularDifference(heading, windDirection)

        return DrivingEnvironmentWindProjection(
            headwindMetersPerSecond: headwind,
            crosswindMetersPerSecond: crosswind,
            relativeAngleDegrees: relativeAngle
        )
    }

    /// 方位角が有限かつ `0..<360` の範囲内かを検証します。
    ///
    /// 責務: 進行方位・風向として有効な角度のみを通過させます。
    /// - Parameter value: 検証対象の方位角（度）。
    /// - Returns: 有効ならその値、無効なら `nil`。
    private static func validAngle(_ value: Double?) -> Double? {
        guard let value, value.isFinite, (0.0..<360.0).contains(value) else {
            return nil
        }
        return value
    }

    /// 風速が有限かつ 0 以上かを検証します。
    ///
    /// 責務: 負値や非有限値を除外した有効な風速のみを通過させます。
    /// - Parameter value: 検証対象の風速（m/s）。
    /// - Returns: 有効ならその値、無効なら `nil`。
    private static func validWindSpeed(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0.0 else {
            return nil
        }
        return value
    }
}
