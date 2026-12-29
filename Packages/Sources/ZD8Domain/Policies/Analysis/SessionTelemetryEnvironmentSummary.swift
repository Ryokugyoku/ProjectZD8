import Foundation

/// 生GPS座標や地名を含まない安全な走行環境要約値です。
nonisolated public struct SessionTelemetryEnvironmentSummary: Codable, Equatable, Sendable {
    /// 雨天・強風条件として扱う風速閾値（m/s）です。
    public static let strongWindThresholdMetersPerSecond: Double = 8.0

    /// 有効外気温（°C、OBD外気温またはWeatherKit平均）です。
    public let averageTemperatureCelsius: Double?
    /// 降雨が観測されたかを示します。
    public let hasRain: Bool
    /// 最大降水強度（mm/h）です。
    public let maxPrecipitationMillimetersPerHour: Double?
    /// 最大風速（m/s）です。
    public let maxWindSpeedMetersPerSecond: Double?
    /// 平均向かい風成分（m/s）です。
    public let averageHeadwindMetersPerSecond: Double?
    /// 最大横風成分の大きさ（m/s）です。
    public let maxCrosswindMetersPerSecond: Double?

    /// 環境条件が「雨天・強風含む」に該当するかを返します。
    public var isRainOrStrongWind: Bool {
        if hasRain {
            return true
        }
        if let maxWindSpeedMetersPerSecond,
           maxWindSpeedMetersPerSecond.isFinite,
           maxWindSpeedMetersPerSecond >= Self.strongWindThresholdMetersPerSecond {
            return true
        }
        if let maxCrosswindMetersPerSecond,
           maxCrosswindMetersPerSecond.isFinite,
           maxCrosswindMetersPerSecond >= Self.strongWindThresholdMetersPerSecond {
            return true
        }
        return false
    }

    /// 数値環境要約を生成します。
    ///
    /// 責務: 地理座標・地名を含まない安全な気象数値要約のみを保持します。
    public init(
        averageTemperatureCelsius: Double? = nil,
        hasRain: Bool = false,
        maxPrecipitationMillimetersPerHour: Double? = nil,
        maxWindSpeedMetersPerSecond: Double? = nil,
        averageHeadwindMetersPerSecond: Double? = nil,
        maxCrosswindMetersPerSecond: Double? = nil
    ) {
        self.averageTemperatureCelsius = averageTemperatureCelsius
        self.hasRain = hasRain
        self.maxPrecipitationMillimetersPerHour = maxPrecipitationMillimetersPerHour
        self.maxWindSpeedMetersPerSecond = maxWindSpeedMetersPerSecond
        self.averageHeadwindMetersPerSecond = averageHeadwindMetersPerSecond
        self.maxCrosswindMetersPerSecond = maxCrosswindMetersPerSecond
    }

    /// `DrivingEnvironmentSnapshot` から座標を除去した安全要約を生成します。
    ///
    /// 責務: スナップショットの気象値だけを抽出し、位置情報・アカウント識別子を完全に切り離します。
    /// - Parameters:
    ///   - snapshot: 取得済み走行環境スナップショット。
    ///   - obdAmbientCelsius: セッションのOBD外気温（°C）平均値。
    public init(snapshot: DrivingEnvironmentSnapshot, obdAmbientCelsius: Double? = nil) {
        let samples = snapshot.samples
        let resolvedTemps = samples.compactMap { $0.effectiveTemperature(obdAmbientCelsius: obdAmbientCelsius).celsius }
            .filter(\.isFinite)
        let averageTemp = resolvedTemps.isEmpty
            ? nil
            : resolvedTemps.reduce(0, +) / Double(resolvedTemps.count)
        let maxPrecip = samples.compactMap(\.precipitationIntensityMillimetersPerHour).filter(\.isFinite).max()
        let maxWind = samples.compactMap(\.windSpeedMetersPerSecond).filter(\.isFinite).max()
        let headwinds = samples.compactMap { $0.windProjection?.headwindMetersPerSecond }.filter(\.isFinite)
        let avgHeadwind = headwinds.isEmpty ? nil : headwinds.reduce(0, +) / Double(headwinds.count)
        let maxCrosswind = samples.compactMap { $0.windProjection?.crosswindMagnitudeMetersPerSecond }
            .filter(\.isFinite)
            .max()
        self.init(
            averageTemperatureCelsius: averageTemp,
            hasRain: (maxPrecip ?? 0) > 0,
            maxPrecipitationMillimetersPerHour: maxPrecip,
            maxWindSpeedMetersPerSecond: maxWind,
            averageHeadwindMetersPerSecond: avgHeadwind,
            maxCrosswindMetersPerSecond: maxCrosswind
        )
    }
}
