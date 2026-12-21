import Foundation

/// 1件の観測(位置または PID の値)の時刻の組です。実時間と、あれば単調時刻を持ちます。
nonisolated public struct TelemetryClockStamp: Equatable, Sendable {
    /// 観測した実時間です。
    public let observedAt: Date
    /// 観測した単調時刻(ナノ秒)です。記録していない古いデータでは `nil` です。
    public let monotonicNanoseconds: UInt64?

    /// 各項目を指定して `TelemetryClockStamp` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        observedAt: Date,
        monotonicNanoseconds: UInt64?
    ) {
        self.observedAt = observedAt
        self.monotonicNanoseconds = monotonicNanoseconds
    }
}
