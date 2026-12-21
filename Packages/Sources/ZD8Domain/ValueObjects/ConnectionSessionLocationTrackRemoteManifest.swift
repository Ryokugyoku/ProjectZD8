/// Asset を取得せずに読める、iCloud 上の軌跡レコードの概要です。
nonisolated public struct ConnectionSessionLocationTrackRemoteManifest: Equatable, Sendable {
    /// 対象の接続セッション。
    public let sessionID: ConnectionSessionID
    /// Asset バイト列の SHA-256(小文字16進)。
    public let manifestDigest: String
    /// サンプルの件数。
    public let sampleCount: Int
    /// 事象の件数。
    public let eventCount: Int

    /// 各項目を指定して `ConnectionSessionLocationTrackRemoteManifest` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        sessionID: ConnectionSessionID,
        manifestDigest: String,
        sampleCount: Int,
        eventCount: Int
    ) {
        self.sessionID = sessionID
        self.manifestDigest = manifestDigest
        self.sampleCount = sampleCount
        self.eventCount = eventCount
    }
}
