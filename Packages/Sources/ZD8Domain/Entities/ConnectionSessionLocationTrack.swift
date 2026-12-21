/// 1セッションの軌跡(サンプルと事象)です。
nonisolated public struct ConnectionSessionLocationTrack: Equatable, Sendable {
    /// 軌跡を所有する接続セッション。
    public let sessionID: ConnectionSessionID
    /// 位置のサンプル(sequence 昇順)。
    public let samples: [ConnectionSessionLocationSample]
    /// 位置記録の状態変化(ordinal 昇順)。
    public let events: [ConnectionSessionLocationEvent]

    /// 軌跡を作ります。
    ///
    /// 責務: セッションID・サンプル・事象をそのまま保持します。
    public init(
        sessionID: ConnectionSessionID,
        samples: [ConnectionSessionLocationSample],
        events: [ConnectionSessionLocationEvent]
    ) {
        self.sessionID = sessionID
        self.samples = samples
        self.events = events
    }

    /// サンプルも事象も無い時に true。
    public var isEmpty: Bool {
        samples.isEmpty && events.isEmpty
    }

    /// 現在の件数と最後の番号から成る水位。空なら `.empty`。
    public var watermark: ConnectionSessionLocationTrackWatermark {
        ConnectionSessionLocationTrackWatermark(
            sampleCount: samples.count,
            lastSampleSequence: samples.last?.sequence,
            eventCount: events.count,
            lastEventOrdinal: events.last?.ordinal
        )
    }
}
