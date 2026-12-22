import Foundation

/// 解析および算出根拠 `ⓘ` で扱う WeatherKit 走行環境観測の全 8 項目です。
nonisolated public enum AnalysisWeatherMetricKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// 外気温（°C）。
    case temperatureCelsius
    /// 相対湿度（0...1）。
    case humidityRatio
    /// 気圧（hPa）。
    case pressureHectopascals
    /// 降水強度（mm/h）。
    case precipitationIntensityMillimetersPerHour
    /// 風速（m/s）。
    case windSpeedMetersPerSecond
    /// 風向（度、0..<360）。
    case windDirectionDegrees
    /// 天気状態識別コード。
    case conditionCode
    /// 天気状態の SF Symbols 名。
    case symbolName

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.weather_metric.\(rawValue)"
    }
}
