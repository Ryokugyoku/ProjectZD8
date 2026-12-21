import Foundation

/// 状態が変わった軌跡の点の印です。
nonisolated public struct RoadRegulationTransitionMark: Equatable, Sendable {
    /// 選んだ時刻軸の秒。
    public let time: TimeInterval
    /// 位置サンプルの連番。
    public let sequence: Int64
    /// 実時間。
    public let observedAt: Date

    /// 各項目を指定して `RoadRegulationTransitionMark` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        time: TimeInterval,
        sequence: Int64,
        observedAt: Date
    ) {
        self.time = time
        self.sequence = sequence
        self.observedAt = observedAt
    }
}
