import Foundation

/// 単一指標のロバスト統計値（中央値・p95・最小・最大・IQR・MAD・サンプル件数）を保持します。
nonisolated public struct TelemetryMetricStatistics: Codable, Equatable, Sendable {
    /// 中央値（p50）です。
    public let median: Double
    /// 95パーセンタイル値です。
    public let p95: Double
    /// 最小値です。
    public let minimum: Double
    /// 最大値です。
    public let maximum: Double
    /// 四分位範囲（Q3 - Q1）です。
    public let iqr: Double
    /// 中央絶対偏差（MAD）です。
    public let mad: Double
    /// 統計計算に使用した有効サンプル件数です。
    public let sampleCount: Int
    /// 非有限値または定義範囲外として除外した件数です。
    public let excludedOutOfRangeCount: Int
    /// 時系列で最後に観測された有効値です。
    public let latestValue: Double?

    /// 各項目を指定して `TelemetryMetricStatistics` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        median: Double,
        p95: Double,
        minimum: Double,
        maximum: Double,
        iqr: Double,
        mad: Double,
        sampleCount: Int,
        excludedOutOfRangeCount: Int,
        latestValue: Double?
    ) {
        self.median = median
        self.p95 = p95
        self.minimum = minimum
        self.maximum = maximum
        self.iqr = iqr
        self.mad = mad
        self.sampleCount = sampleCount
        self.excludedOutOfRangeCount = excludedOutOfRangeCount
        self.latestValue = latestValue
    }

    /// 有限数値列からロバスト統計値を算出します。
    ///
    /// 責務: 空配列を `nil` とし、1件以上の有限数値から中央値・p95・IQR・MAD等を決定論的に計算します。
    /// - Parameters:
    ///   - values: 時系列順の有効数値配列。
    ///   - excludedOutOfRangeCount: 範囲外または非有限値として除外された件数。
    /// - Returns: 算出された統計値。有効値が0件の場合は `nil`。
    public static func compute(from values: [Double], excludedOutOfRangeCount: Int = 0) -> TelemetryMetricStatistics? {
        let finiteValues = values.filter(\.isFinite)
        guard !finiteValues.isEmpty else {
            return nil
        }
        let sorted = finiteValues.sorted()
        let median = quantile(sorted, ratio: 0.5)
        let p95 = quantile(sorted, ratio: 0.95)
        let q1 = quantile(sorted, ratio: 0.25)
        let q3 = quantile(sorted, ratio: 0.75)
        let deviations = sorted.map { abs($0 - median) }.sorted()
        let mad = quantile(deviations, ratio: 0.5)
        return TelemetryMetricStatistics(
            median: median,
            p95: p95,
            minimum: sorted[0],
            maximum: sorted[sorted.count - 1],
            iqr: max(0, q3 - q1),
            mad: mad,
            sampleCount: sorted.count,
            excludedOutOfRangeCount: max(0, excludedOutOfRangeCount),
            latestValue: finiteValues.last
        )
    }

    /// 昇順ソート済み配列の指定分位点（線形補間）を計算します。
    ///
    /// 責務: 任意の分位点（0.0〜1.0）を単一要素でも安全に補間算出します。
    /// - Parameters:
    ///   - sorted: 昇順に整列済みの非空配列。
    ///   - ratio: 分位点比率（0.0〜1.0）。
    /// - Returns: 補間された分位値。
    public static func quantile(_ sorted: [Double], ratio: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        if sorted.count == 1 { return sorted[0] }
        let clampedRatio = min(max(ratio, 0), 1)
        let position = clampedRatio * Double(sorted.count - 1)
        let lowerIndex = Int(floor(position))
        let upperIndex = Int(ceil(position))
        let fraction = position - Double(lowerIndex)
        return sorted[lowerIndex] + (sorted[upperIndex] - sorted[lowerIndex]) * fraction
    }
}
