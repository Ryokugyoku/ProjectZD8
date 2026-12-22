import Foundation

/// 複数セッションの WeatherKit 走行環境観測をフィルタ適用後に統合した集計結果です。
nonisolated public struct AnalysisEnvironmentAggregate: Equatable, Sendable {
    /// 適用された共通天候フィルタです。
    public let appliedFilter: AnalysisWeatherFilter
    /// 入力となったスナップショットの総セッション数です。
    public let totalSnapshotCount: Int
    /// フィルタ条件に一致したセッション数です。
    public let matchedSessionCount: Int
    /// 一致したセッションに含まれる合計環境サンプル点数です。
    public let totalSampleCount: Int
    /// セッション平均値から算出した平均外気温（°C）です。
    public let averageTemperatureCelsius: Double?
    /// 一致セッション中の最低外気温（°C）です。
    public let minimumTemperatureCelsius: Double?
    /// 一致セッション中の最高外気温（°C）です。
    public let maximumTemperatureCelsius: Double?
    /// 平均相対湿度（0...1）です。
    public let averageHumidityRatio: Double?
    /// 最大相対湿度（0...1）です。
    public let maximumHumidityRatio: Double?
    /// 平均気圧（hPa）です。
    public let averagePressureHectopascals: Double?
    /// 最低気圧（hPa）です。
    public let minimumPressureHectopascals: Double?
    /// 最高気圧（hPa）です。
    public let maximumPressureHectopascals: Double?
    /// 最大降水強度（mm/h）です。
    public let maximumPrecipitationIntensityMillimetersPerHour: Double?
    /// 一致セッションのうち降水観測を含むセッション数です。
    public let precipitationSessionCount: Int
    /// 平均風速（m/s）です。
    public let averageWindSpeedMetersPerSecond: Double?
    /// 最大風速（m/s）です。
    public let maximumWindSpeedMetersPerSecond: Double?
    /// 単位ベクトル平均による代表風向（度、0..<360）です。
    public let dominantWindDirectionDegrees: Double?
    /// 平均向かい風成分（m/s）です。
    public let averageHeadwindMetersPerSecond: Double?
    /// 最大横風成分の大きさ（m/s）です。
    public let maximumCrosswindMagnitudeMetersPerSecond: Double?
    /// 最頻の天気状態識別コードです。
    public let dominantConditionCode: String?
    /// 最頻の天気状態 SF Symbols 名です。
    public let dominantSymbolName: String?
    /// 平均湿り空気密度の参考値（kg/m^3）です。
    public let averageAirDensityKilogramsPerCubicMeter: Double?
    /// 一致セッション群で 1 件以上観測された WeatherKit 項目の集合です。
    public let availableWeatherMetrics: Set<AnalysisWeatherMetricKind>
    /// セッション ID ごとの単一セッション要約辞書（一致セッションのみ）です。
    public let matchedSummariesBySessionID: [ConnectionSessionID: AnalysisEnvironmentSessionSummary]

    /// 複数セッション環境集計結果を生成します。
    ///
    /// 責務: フィルタ済みセッション群から WeatherKit 全 8 項目および湿り空気密度・風向投影の集約値を保持します。
    public init(
        appliedFilter: AnalysisWeatherFilter,
        totalSnapshotCount: Int,
        matchedSessionCount: Int,
        totalSampleCount: Int,
        averageTemperatureCelsius: Double? = nil,
        minimumTemperatureCelsius: Double? = nil,
        maximumTemperatureCelsius: Double? = nil,
        averageHumidityRatio: Double? = nil,
        maximumHumidityRatio: Double? = nil,
        averagePressureHectopascals: Double? = nil,
        minimumPressureHectopascals: Double? = nil,
        maximumPressureHectopascals: Double? = nil,
        maximumPrecipitationIntensityMillimetersPerHour: Double? = nil,
        precipitationSessionCount: Int = 0,
        averageWindSpeedMetersPerSecond: Double? = nil,
        maximumWindSpeedMetersPerSecond: Double? = nil,
        dominantWindDirectionDegrees: Double? = nil,
        averageHeadwindMetersPerSecond: Double? = nil,
        maximumCrosswindMagnitudeMetersPerSecond: Double? = nil,
        dominantConditionCode: String? = nil,
        dominantSymbolName: String? = nil,
        averageAirDensityKilogramsPerCubicMeter: Double? = nil,
        availableWeatherMetrics: Set<AnalysisWeatherMetricKind> = [],
        matchedSummariesBySessionID: [ConnectionSessionID: AnalysisEnvironmentSessionSummary] = [:]
    ) {
        self.appliedFilter = appliedFilter
        self.totalSnapshotCount = max(0, totalSnapshotCount)
        self.matchedSessionCount = max(0, matchedSessionCount)
        self.totalSampleCount = max(0, totalSampleCount)
        self.averageTemperatureCelsius = averageTemperatureCelsius
        self.minimumTemperatureCelsius = minimumTemperatureCelsius
        self.maximumTemperatureCelsius = maximumTemperatureCelsius
        self.averageHumidityRatio = averageHumidityRatio
        self.maximumHumidityRatio = maximumHumidityRatio
        self.averagePressureHectopascals = averagePressureHectopascals
        self.minimumPressureHectopascals = minimumPressureHectopascals
        self.maximumPressureHectopascals = maximumPressureHectopascals
        self.maximumPrecipitationIntensityMillimetersPerHour = maximumPrecipitationIntensityMillimetersPerHour
        self.precipitationSessionCount = max(0, precipitationSessionCount)
        self.averageWindSpeedMetersPerSecond = averageWindSpeedMetersPerSecond
        self.maximumWindSpeedMetersPerSecond = maximumWindSpeedMetersPerSecond
        self.dominantWindDirectionDegrees = dominantWindDirectionDegrees
        self.averageHeadwindMetersPerSecond = averageHeadwindMetersPerSecond
        self.maximumCrosswindMagnitudeMetersPerSecond = maximumCrosswindMagnitudeMetersPerSecond
        self.dominantConditionCode = dominantConditionCode
        self.dominantSymbolName = dominantSymbolName
        self.averageAirDensityKilogramsPerCubicMeter = averageAirDensityKilogramsPerCubicMeter
        self.availableWeatherMetrics = availableWeatherMetrics
        self.matchedSummariesBySessionID = matchedSummariesBySessionID
    }
}
