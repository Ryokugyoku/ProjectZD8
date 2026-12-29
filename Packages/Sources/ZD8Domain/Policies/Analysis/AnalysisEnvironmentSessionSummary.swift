import Foundation

/// 単一セッションの WeatherKit 全 8 項目および風向投影を GPS 座標なしで要約した値です。
nonisolated public struct AnalysisEnvironmentSessionSummary: Codable, Equatable, Sendable {
    /// 有効外気温（°C、OBD 外気温または WeatherKit 外気温平均）です。
    public let averageTemperatureCelsius: Double?
    /// 平均相対湿度（0...1）です。
    public let averageHumidityRatio: Double?
    /// 最大相対湿度（0...1）です。
    public let maxHumidityRatio: Double?
    /// 平均気圧（hPa）です。
    public let averagePressureHectopascals: Double?
    /// 最大降水強度（mm/h）です。
    public let maxPrecipitationIntensityMillimetersPerHour: Double?
    /// 降雨または降水が観測されたかを示します。
    public let hasPrecipitation: Bool
    /// 平均風速（m/s）です。
    public let averageWindSpeedMetersPerSecond: Double?
    /// 最大風速（m/s）です。
    public let maxWindSpeedMetersPerSecond: Double?
    /// ベクトル平均による代表風向（度、0..<360）です。
    public let dominantWindDirectionDegrees: Double?
    /// 平均向かい風成分（m/s）です。
    public let averageHeadwindMetersPerSecond: Double?
    /// 最大横風成分の大きさ（m/s）です。
    public let maxCrosswindMagnitudeMetersPerSecond: Double?
    /// 最頻の天気状態識別コードです。
    public let dominantConditionCode: String?
    /// 最頻の天気状態 SF Symbols 名です。
    public let dominantSymbolName: String?
    /// 湿り空気密度の参考値（kg/m^3）です。
    public let airDensityKilogramsPerCubicMeter: Double?
    /// 実際に観測値が含まれていた WeatherKit 項目の集合です。
    public let observedMetrics: Set<AnalysisWeatherMetricKind>
    /// 元スナップショットに含まれるサンプル点数です。
    public let sampleCount: Int

    /// 単一セッション環境要約を生成します。
    ///
    /// 責務: GPS 座標を除去した WeatherKit 全 8 項目要約値を保持します。
    public init(
        averageTemperatureCelsius: Double? = nil,
        averageHumidityRatio: Double? = nil,
        maxHumidityRatio: Double? = nil,
        averagePressureHectopascals: Double? = nil,
        maxPrecipitationIntensityMillimetersPerHour: Double? = nil,
        hasPrecipitation: Bool = false,
        averageWindSpeedMetersPerSecond: Double? = nil,
        maxWindSpeedMetersPerSecond: Double? = nil,
        dominantWindDirectionDegrees: Double? = nil,
        averageHeadwindMetersPerSecond: Double? = nil,
        maxCrosswindMagnitudeMetersPerSecond: Double? = nil,
        dominantConditionCode: String? = nil,
        dominantSymbolName: String? = nil,
        airDensityKilogramsPerCubicMeter: Double? = nil,
        observedMetrics: Set<AnalysisWeatherMetricKind> = [],
        sampleCount: Int = 0
    ) {
        self.averageTemperatureCelsius = averageTemperatureCelsius
        self.averageHumidityRatio = averageHumidityRatio
        self.maxHumidityRatio = maxHumidityRatio
        self.averagePressureHectopascals = averagePressureHectopascals
        self.maxPrecipitationIntensityMillimetersPerHour = maxPrecipitationIntensityMillimetersPerHour
        self.hasPrecipitation = hasPrecipitation
        self.averageWindSpeedMetersPerSecond = averageWindSpeedMetersPerSecond
        self.maxWindSpeedMetersPerSecond = maxWindSpeedMetersPerSecond
        self.dominantWindDirectionDegrees = dominantWindDirectionDegrees
        self.averageHeadwindMetersPerSecond = averageHeadwindMetersPerSecond
        self.maxCrosswindMagnitudeMetersPerSecond = maxCrosswindMagnitudeMetersPerSecond
        self.dominantConditionCode = dominantConditionCode
        self.dominantSymbolName = dominantSymbolName
        self.airDensityKilogramsPerCubicMeter = airDensityKilogramsPerCubicMeter
        self.observedMetrics = observedMetrics
        self.sampleCount = max(0, sampleCount)
    }
}
