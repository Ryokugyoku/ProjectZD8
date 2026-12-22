import Foundation

/// 解析画面群（ハブおよび 5 詳細画面）で共通使用する天候・気象フィルタ条件です。
nonisolated public enum AnalysisWeatherFilter: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    /// 全天候のセッションを対象とします。
    case all
    /// 降水がなく、強風も含まない穏やかで乾燥した条件を対象とします。
    case dryAndClear
    /// 降雨・降水、高湿度（80% 以上）、または湿潤な天気状態の条件を対象とします。
    case rainOrWet
    /// 風速または横風成分が 8.0 m/s 以上の強風条件を対象とします。
    case strongWind
    /// 有効外気温が 10.0 °C 未満の低温条件を対象とします。
    case lowTemperature
    /// 有効外気温が 30.0 °C 以上の高温条件を対象とします。
    case highTemperature

    /// 強風と判定する風速しきい値（m/s）です。
    public static let strongWindThresholdMetersPerSecond: Double = 8.0
    /// 湿潤と判定する相対湿度しきい値（0...1）です。
    public static let highHumidityThresholdRatio: Double = 0.80
    /// 低温帯として扱う外気温上限（°C）です。
    public static let lowTemperatureUpperBoundCelsius: Double = 10.0
    /// 高温帯として扱う外気温下限（°C）です。
    public static let highTemperatureLowerBoundCelsius: Double = 30.0

    /// 表示用のローカライズキーです。
    public var localizationKey: String {
        "analysis.weather_filter.\(rawValue)"
    }

    /// 指定した単一セッション環境要約が現在のフィルタ条件に一致するかを判定します。
    ///
    /// 責務: WeatherKit 全 8 項目から要約されたセッション環境値に対して、天候・風・温度帯の条件判定を行います。
    /// 環境要約が `nil` の場合、`.all` のみ一致し、気象条件を要求する他フィルタでは除外します。
    /// - Parameter summary: 対象セッションの環境要約。未取得時は `nil`。
    /// - Returns: フィルタ条件に一致する場合は `true`。
    public func matches(summary: AnalysisEnvironmentSessionSummary?) -> Bool {
        if self == .all {
            return true
        }
        guard let summary else {
            return false
        }
        switch self {
        case .all:
            return true
        case .dryAndClear:
            return matchesDryAndClear(summary)
        case .rainOrWet:
            return matchesRainOrWet(summary)
        case .strongWind:
            return matchesStrongWind(summary)
        case .lowTemperature:
            return matchesLowTemperature(summary)
        case .highTemperature:
            return matchesHighTemperature(summary)
        }
    }

    /// 低温帯条件に一致するかを判定します。
    ///
    /// 責務: 有効外気温が有限かつ低温上限未満かを判定します。
    private func matchesLowTemperature(_ summary: AnalysisEnvironmentSessionSummary) -> Bool {
        guard let temperature = summary.averageTemperatureCelsius, temperature.isFinite else { return false }
        return temperature < Self.lowTemperatureUpperBoundCelsius
    }

    /// 高温帯条件に一致するかを判定します。
    ///
    /// 責務: 有効外気温が有限かつ高温下限以上かを判定します。
    private func matchesHighTemperature(_ summary: AnalysisEnvironmentSessionSummary) -> Bool {
        guard let temperature = summary.averageTemperatureCelsius, temperature.isFinite else { return false }
        return temperature >= Self.highTemperatureLowerBoundCelsius
    }

    /// 晴天・乾燥条件に一致するかを判定します。
    ///
    /// 責務: 降水・湿潤・強風いずれにも該当しない穏やかな条件であることを確かめます。
    private func matchesDryAndClear(_ summary: AnalysisEnvironmentSessionSummary) -> Bool {
        !matchesRainOrWet(summary) && !matchesStrongWind(summary)
    }

    /// 雨天・湿潤条件に一致するかを判定します。
    ///
    /// 責務: 降水観測、高湿度、または湿潤系天気状態コードの有無を判定します。
    private func matchesRainOrWet(_ summary: AnalysisEnvironmentSessionSummary) -> Bool {
        if summary.hasPrecipitation {
            return true
        }
        if let maxHumidity = summary.maxHumidityRatio,
           maxHumidity.isFinite,
           maxHumidity >= Self.highHumidityThresholdRatio {
            return true
        }
        return Self.isWetConditionCode(summary.dominantConditionCode)
    }

    /// 強風条件に一致するかを判定します。
    ///
    /// 責務: 最大風速または最大横風大きさが強風しきい値以上かを判定します。
    private func matchesStrongWind(_ summary: AnalysisEnvironmentSessionSummary) -> Bool {
        if let maxWind = summary.maxWindSpeedMetersPerSecond,
           maxWind.isFinite,
           maxWind >= Self.strongWindThresholdMetersPerSecond {
            return true
        }
        if let maxCrosswind = summary.maxCrosswindMagnitudeMetersPerSecond,
           maxCrosswind.isFinite,
           maxCrosswind >= Self.strongWindThresholdMetersPerSecond {
            return true
        }
        return false
    }

    /// 天気状態コードが降水・湿潤系を表すかを判定します。
    ///
    /// 責務: WeatherKit `WeatherCondition.rawValue` 等の降水・霧・悪天識別子を判定します。
    private static func isWetConditionCode(_ code: String?) -> Bool {
        guard let normalized = code?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return false
        }
        let wetTokens = ["rain", "drizzle", "storm", "snow", "sleet", "hail", "wintry", "flurries", "fog"]
        return wetTokens.contains { normalized.contains($0) }
    }
}
