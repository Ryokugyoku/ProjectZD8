import Foundation

/// 1件のOBD要求に対応する未デコード応答ログです。
nonisolated public struct ConnectionSessionRawLogEntry: Codable, Equatable, Sendable {
    /// セッション内で単調増加する記録順序です。
    public let sequence: Int64
    /// 応答を観測した実時間です。
    public let observedAt: Date
    /// 要求バッチ開始から応答群を受け取るまでの単調時間です。
    public let batchElapsedNanoseconds: UInt64
    /// OBD Service番号です。
    public let service: UInt8
    /// Service内PID番号です。
    public let pid: UInt8
    /// 数値化や単位変換を適用していない応答データバイトです。
    public let payload: [UInt8]
    /// 応答を観測した時点の単調時計のナノ秒値です。記録していない既存行では `nil` です。
    public let monotonicNanoseconds: UInt64?
    /// 応答が属する連続取得区間の番号です。記録していない既存行では `nil` です。
    public let segmentOrdinal: Int?

    /// 未デコード応答をセッション内の記録順序へ固定して生成します。
    ///
    /// 責務: 1件のRaw OBD応答を学習元として再現可能なセッションログへ変換します。
    /// - Parameters:
    ///   - sequence: セッション内で重複しない単調増加番号。
    ///   - observedAt: 応答を観測した実時間。
    ///   - batchElapsedNanoseconds: 要求バッチ開始から応答群受信までの単調時間。
    ///   - service: OBD Service番号。
    ///   - pid: Service内PID番号。
    ///   - payload: 未デコード応答データバイト。
    ///   - monotonicNanoseconds: 観測時点の単調時計ナノ秒値。記録しない場合は `nil`。
    ///   - segmentOrdinal: 所属する連続取得区間の番号。記録しない場合は `nil`。
    public init(
        sequence: Int64,
        observedAt: Date,
        batchElapsedNanoseconds: UInt64,
        service: UInt8,
        pid: UInt8,
        payload: [UInt8],
        monotonicNanoseconds: UInt64? = nil,
        segmentOrdinal: Int? = nil
    ) {
        self.sequence = sequence
        self.observedAt = observedAt
        self.batchElapsedNanoseconds = batchElapsedNanoseconds
        self.service = service
        self.pid = pid
        self.payload = payload
        self.monotonicNanoseconds = monotonicNanoseconds
        self.segmentOrdinal = segmentOrdinal
    }
}
