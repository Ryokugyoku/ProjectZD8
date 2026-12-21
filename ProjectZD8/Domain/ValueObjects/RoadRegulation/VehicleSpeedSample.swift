import Foundation

/// 時刻軸の上の車速1点です。
nonisolated public struct VehicleSpeedSample: Equatable, Sendable {
    /// 選んだ時刻軸の秒。
    public let time: TimeInterval
    /// 車速(km/h)。
    public let kph: Double

    /// 各項目を指定して `VehicleSpeedSample` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        time: TimeInterval,
        kph: Double
    ) {
        self.time = time
        self.kph = kph
    }
}
