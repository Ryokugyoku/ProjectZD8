import Foundation

/// ローカルに保存する、軌跡の同期記録1行です。
nonisolated public struct ConnectionSessionLocationTrackSyncRecord: Equatable, Sendable {
    /// 対象の接続セッション。
    public let sessionID: ConnectionSessionID
    /// 同期記録の由来。
    public let origin: ConnectionSessionLocationTrackSyncOrigin
    /// iCloud に保存された Asset バイト列の SHA-256(小文字16進)。
    public let manifestDigest: String
    /// 同期した時点の水位。
    public let watermark: ConnectionSessionLocationTrackWatermark
    /// 同期した時刻。
    public let syncedAt: Date

    /// 各項目を指定して `ConnectionSessionLocationTrackSyncRecord` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        sessionID: ConnectionSessionID,
        origin: ConnectionSessionLocationTrackSyncOrigin,
        manifestDigest: String,
        watermark: ConnectionSessionLocationTrackWatermark,
        syncedAt: Date
    ) {
        self.sessionID = sessionID
        self.origin = origin
        self.manifestDigest = manifestDigest
        self.watermark = watermark
        self.syncedAt = syncedAt
    }
}
