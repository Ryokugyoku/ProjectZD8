import Foundation

/// Capability 駆動で取得された AT 油温（`0x21/0x17` 等）の温度分布・高温度帯集計結果です。
nonisolated public struct ATFTemperatureSummary: Equatable, Sendable {
    /// 観測された最大 AT 油温（°C）です。
    public let maxTemperatureCelsius: Double
    /// 観測された平均 AT 油温（°C）です。
    public let averageTemperatureCelsius: Double
    /// 観測された最小 AT 油温（°C）です。
    public let minimumTemperatureCelsius: Double
    /// 高温度帯として判定する参照しきい値（°C）です。
    public let highTemperatureThresholdCelsius: Double
    /// 高温度帯に滞在した累積時間（秒）です。
    public let highTemperatureDurationSeconds: Double
    /// 全有効計測時間に対する高温度帯滞在比率（0.0...1.0）です。
    public let highTemperatureRatio: Double
    /// 集計に使用した AT 油温サンプル件数です。
    public let sampleCount: Int
    /// 算出根拠インスペクター用の詳細記述です。
    public let evidence: CalculationEvidenceDescriptor

    /// AT 油温の集計結果を生成します。
    ///
    /// 責務: AT 油温の最大・平均・最小・高温度帯滞在時間および算出根拠を保持します。
    /// - Parameters:
    ///   - maxTemperatureCelsius: 最大温度（°C）。
    ///   - averageTemperatureCelsius: 平均温度（°C）。
    ///   - minimumTemperatureCelsius: 最小温度（°C）。
    ///   - highTemperatureThresholdCelsius: 高温度帯しきい値（°C）。
    ///   - highTemperatureDurationSeconds: 高温度帯滞在時間（秒）。
    ///   - highTemperatureRatio: 高温度帯滞在比率（0.0...1.0）。
    ///   - sampleCount: サンプル件数。
    ///   - evidence: 算出根拠記述。
    public init(
        maxTemperatureCelsius: Double,
        averageTemperatureCelsius: Double,
        minimumTemperatureCelsius: Double,
        highTemperatureThresholdCelsius: Double,
        highTemperatureDurationSeconds: Double,
        highTemperatureRatio: Double,
        sampleCount: Int,
        evidence: CalculationEvidenceDescriptor
    ) {
        self.maxTemperatureCelsius = maxTemperatureCelsius
        self.averageTemperatureCelsius = averageTemperatureCelsius
        self.minimumTemperatureCelsius = minimumTemperatureCelsius
        self.highTemperatureThresholdCelsius = highTemperatureThresholdCelsius
        self.highTemperatureDurationSeconds = max(0, highTemperatureDurationSeconds)
        self.highTemperatureRatio = min(max(0, highTemperatureRatio), 1)
        self.sampleCount = max(0, sampleCount)
        self.evidence = evidence
    }
}
