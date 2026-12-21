import Foundation

/// 突き合わせに使う軌跡の1点です。
nonisolated public struct RoadRegulationTrackPoint: Equatable, Sendable {
    /// 位置サンプルの連番。
    public let sequence: Int64
    /// 選んだ時刻軸の秒。
    public let time: TimeInterval
    /// 実時間(時間帯・曜日の条件に使う)。
    public let observedAt: Date
    /// 座標。
    public let coordinate: GeoCoordinate
    /// 水平精度(m)。
    public let horizontalAccuracyMeters: Double
    /// 進行方向(度、北0・時計回り)。無ければ `nil`。
    public let courseDegrees: Double?
    /// GPS の速さ(m/s)。無ければ `nil`。
    public let gpsSpeedMetersPerSecond: Double?

    /// 各項目を指定して `RoadRegulationTrackPoint` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        sequence: Int64,
        time: TimeInterval,
        observedAt: Date,
        coordinate: GeoCoordinate,
        horizontalAccuracyMeters: Double,
        courseDegrees: Double?,
        gpsSpeedMetersPerSecond: Double?
    ) {
        self.sequence = sequence
        self.time = time
        self.observedAt = observedAt
        self.coordinate = coordinate
        self.horizontalAccuracyMeters = horizontalAccuracyMeters
        self.courseDegrees = courseDegrees
        self.gpsSpeedMetersPerSecond = gpsSpeedMetersPerSecond
    }
}
