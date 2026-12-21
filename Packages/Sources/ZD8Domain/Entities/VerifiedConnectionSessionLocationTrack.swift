/// digest の照合を済ませた、iCloud から取得した軌跡です。
nonisolated public struct VerifiedConnectionSessionLocationTrack: Equatable, Sendable {
    /// 復号した軌跡。
    public let track: ConnectionSessionLocationTrack
    /// 照合済みの Asset バイト列の SHA-256(小文字16進)。
    public let manifestDigest: String

    /// 各項目を指定して `VerifiedConnectionSessionLocationTrack` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        track: ConnectionSessionLocationTrack,
        manifestDigest: String
    ) {
        self.track = track
        self.manifestDigest = manifestDigest
    }
}
