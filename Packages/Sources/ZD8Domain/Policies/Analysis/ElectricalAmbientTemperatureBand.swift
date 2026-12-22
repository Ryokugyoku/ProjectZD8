import Foundation

/// 電装・ヘルス解析で始動最低電圧の推移を層別化する外気温帯区分です。
nonisolated public enum ElectricalAmbientTemperatureBand: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// 低温帯（10.0 °C 未満）です。
    case low
    /// 常温帯（10.0 °C 以上 25.0 °C 未満）です。
    case normal
    /// 高温帯（25.0 °C 以上）です。
    case high

    /// 低温帯と常温帯の境界温度（°C）です。
    public static let lowUpperBoundCelsius: Double = 10.0
    /// 常温帯と高温帯の境界温度（°C）です。
    public static let highLowerBoundCelsius: Double = 25.0

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.electrical.temperature_band.\(rawValue)"
    }

    /// 外気温（°C）に対応する温度帯区分を返します。
    ///
    /// 責務: 有限な外気温値を低温（<10°C）・常温（10..<25°C）・高温（>=25°C）へ決定論的に分類します。
    /// - Parameter temperatureCelsius: 有効外気温（°C）。未取得時は `nil`。
    /// - Returns: 分類された温度帯。入力が `nil` または非有限値の場合は `nil`。
    public static func band(for temperatureCelsius: Double?) -> ElectricalAmbientTemperatureBand? {
        guard let temperatureCelsius, temperatureCelsius.isFinite else {
            return nil
        }
        if temperatureCelsius < lowUpperBoundCelsius {
            return .low
        }
        if temperatureCelsius >= highLowerBoundCelsius {
            return .high
        }
        return .normal
    }
}
