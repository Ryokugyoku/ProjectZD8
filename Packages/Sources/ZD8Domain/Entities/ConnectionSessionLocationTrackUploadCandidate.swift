/// アップロード候補のセッションと、その時点のローカル水位・同期記録です。
nonisolated public struct ConnectionSessionLocationTrackUploadCandidate: Equatable, Sendable {
    /// 対象の接続セッション。
    public let sessionID: ConnectionSessionID
    /// ローカルの軌跡の水位。
    public let localWatermark: ConnectionSessionLocationTrackWatermark
    /// 既存の同期記録。無ければ nil。
    public let syncRecord: ConnectionSessionLocationTrackSyncRecord?

    /// 各項目を指定して `ConnectionSessionLocationTrackUploadCandidate` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        sessionID: ConnectionSessionID,
        localWatermark: ConnectionSessionLocationTrackWatermark,
        syncRecord: ConnectionSessionLocationTrackSyncRecord?
    ) {
        self.sessionID = sessionID
        self.localWatermark = localWatermark
        self.syncRecord = syncRecord
    }
}
