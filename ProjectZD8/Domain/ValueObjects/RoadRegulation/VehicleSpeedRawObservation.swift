import Foundation

/// Raw ログから取り出した車速1点(時刻の軸を選ぶ前)です。
nonisolated public struct VehicleSpeedRawObservation: Equatable, Sendable {
    /// 実時間。
    public let observedAt: Date
    /// 単調時計の時刻(ナノ秒)。旧い記録では `nil`。
    public let monotonicNanoseconds: UInt64?
    /// 車速(km/h)。
    public let kph: Double

    /// 各項目を指定して `VehicleSpeedRawObservation` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        observedAt: Date,
        monotonicNanoseconds: UInt64?,
        kph: Double
    ) {
        self.observedAt = observedAt
        self.monotonicNanoseconds = monotonicNanoseconds
        self.kph = kph
    }
}
