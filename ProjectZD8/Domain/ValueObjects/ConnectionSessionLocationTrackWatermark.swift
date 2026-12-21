/// 追記だけの位置表の「どこまで」を表す水位です。等しければ内容も同じとみなします。
nonisolated public struct ConnectionSessionLocationTrackWatermark: Equatable, Sendable {
    /// サンプルの件数。
    public let sampleCount: Int
    /// 最後のサンプルの sequence。サンプルが無ければ nil。
    public let lastSampleSequence: Int64?
    /// 事象の件数。
    public let eventCount: Int
    /// 最後の事象の ordinal。事象が無ければ nil。
    public let lastEventOrdinal: Int?

    /// 各項目を指定して `ConnectionSessionLocationTrackWatermark` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        sampleCount: Int,
        lastSampleSequence: Int64?,
        eventCount: Int,
        lastEventOrdinal: Int?
    ) {
        self.sampleCount = sampleCount
        self.lastSampleSequence = lastSampleSequence
        self.eventCount = eventCount
        self.lastEventOrdinal = lastEventOrdinal
    }

    /// サンプルも事象も無い水位。
    public static let empty = ConnectionSessionLocationTrackWatermark(
        sampleCount: 0,
        lastSampleSequence: nil,
        eventCount: 0,
        lastEventOrdinal: nil
    )
}
