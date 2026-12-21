import Foundation

/// 走行ルートの1点です。精度の検査を通った位置のサンプルを表します。
nonisolated public struct DrivingRoutePoint: Equatable, Sendable {
    /// 元のサンプルのセッション内の連番です。
    public let sequence: Int64
    /// 位置の座標です。
    public let coordinate: GeoCoordinate
    /// 位置を観測した実時間です。
    public let observedAt: Date
    /// 位置を観測した単調時刻(ナノ秒)です。
    public let monotonicNanoseconds: UInt64
    /// 水平精度(m)です。
    public let horizontalAccuracyMeters: Double
    /// 標高(海抜、m)です。無い時は `nil` です。
    public let altitudeMeters: Double?
    /// 垂直精度(m)です。無い時は `nil` です。
    public let verticalAccuracyMeters: Double?

    /// 各項目を指定して `DrivingRoutePoint` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        sequence: Int64,
        coordinate: GeoCoordinate,
        observedAt: Date,
        monotonicNanoseconds: UInt64,
        horizontalAccuracyMeters: Double,
        altitudeMeters: Double?,
        verticalAccuracyMeters: Double?
    ) {
        self.sequence = sequence
        self.coordinate = coordinate
        self.observedAt = observedAt
        self.monotonicNanoseconds = monotonicNanoseconds
        self.horizontalAccuracyMeters = horizontalAccuracyMeters
        self.altitudeMeters = altitudeMeters
        self.verticalAccuracyMeters = verticalAccuracyMeters
    }
}
