import Foundation

/// 軌跡を区間に分ける時のしきい値です。段階3(詳細の地図)と段階4(解析)で共通に使います。
nonisolated public struct DrivingRouteSegmentationThresholds: Equatable, Sendable {
    /// 標準のしきい値です(正確 10 s・50 m、概略 1,200 s・5,000 m、位置の飛び 90 m/s)。
    public static let standard = DrivingRouteSegmentationThresholds(
        preciseMaximumGapSeconds: 10,
        approximateMaximumGapSeconds: 1_200,
        preciseMaximumHorizontalAccuracyMeters: 50,
        approximateMaximumHorizontalAccuracyMeters: 5_000,
        maximumImpliedSpeedMetersPerSecond: 90
    )

    /// 正確な位置の区間で、隣り合う点をつなぐ最大の時間差(秒、ちょうどはつなぐ)です。
    public let preciseMaximumGapSeconds: TimeInterval
    /// 概略の位置の区間で、隣り合う点をつなぐ最大の時間差(秒、ちょうどはつなぐ)です。
    public let approximateMaximumGapSeconds: TimeInterval
    /// 正確な位置で残す最大の水平精度(m、ちょうどは残す)です。
    public let preciseMaximumHorizontalAccuracyMeters: Double
    /// 概略の位置で残す最大の水平精度(m、ちょうどは残す)です。
    public let approximateMaximumHorizontalAccuracyMeters: Double
    /// 隣り合う点の「距離 ÷ 時間差」の上限(m/s、ちょうどは残す)です。超えたら位置の飛びとして切ります。
    public let maximumImpliedSpeedMetersPerSecond: Double

    /// 各項目を指定して `DrivingRouteSegmentationThresholds` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        preciseMaximumGapSeconds: TimeInterval,
        approximateMaximumGapSeconds: TimeInterval,
        preciseMaximumHorizontalAccuracyMeters: Double,
        approximateMaximumHorizontalAccuracyMeters: Double,
        maximumImpliedSpeedMetersPerSecond: Double
    ) {
        self.preciseMaximumGapSeconds = preciseMaximumGapSeconds
        self.approximateMaximumGapSeconds = approximateMaximumGapSeconds
        self.preciseMaximumHorizontalAccuracyMeters = preciseMaximumHorizontalAccuracyMeters
        self.approximateMaximumHorizontalAccuracyMeters = approximateMaximumHorizontalAccuracyMeters
        self.maximumImpliedSpeedMetersPerSecond = maximumImpliedSpeedMetersPerSecond
    }
}
