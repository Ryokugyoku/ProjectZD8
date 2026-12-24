import Foundation

/// CloudKit Public DB 共通PIDマスタの型式別同期状態とネガティブキャッシュです。
nonisolated public struct PublicPIDMasterSyncState: Equatable, Sendable {
    /// 既定の自動再取得抑止TTL（24時間）です。
    public static let defaultStaleTTL: TimeInterval = 86_400

    /// 正規化済みの車両型式コードです。
    public let vehicleModelCode: String
    /// 検証を通過してローカル反映済みの連続最大改訂番号です。
    public let lastSyncedRevision: Int
    /// 最後に有効差分または0件同期を完了した日時です。
    public let lastSyncedAt: Date?
    /// 最後にPublic DBへ問い合わせを試行した日時です。
    public let lastAttemptedAt: Date?
    /// レート制限等で次回問い合わせを控える期限日時です。
    public let retryAfterUntil: Date?
    /// 直近の同期失敗コードです。正常終了時は `nil` です。
    public let lastErrorCode: String?

    /// 型式別のPublic DB同期状態を生成します。
    ///
    /// 責務: 差分同期の開始改訂番号、24時間TTL、バックオフ期限を不変値として保持します。
    /// - Parameters:
    ///   - vehicleModelCode: 正規化済みの車両型式コード。
    ///   - lastSyncedRevision: 反映済みの連続最大改訂番号。
    ///   - lastSyncedAt: 最終同期成功日時。
    ///   - lastAttemptedAt: 最終同期試行日時。
    ///   - retryAfterUntil: バックオフ期限日時。
    ///   - lastErrorCode: 直近エラーコード。
    public init(
        vehicleModelCode: String,
        lastSyncedRevision: Int = 0,
        lastSyncedAt: Date? = nil,
        lastAttemptedAt: Date? = nil,
        retryAfterUntil: Date? = nil,
        lastErrorCode: String? = nil
    ) {
        self.vehicleModelCode = vehicleModelCode
        self.lastSyncedRevision = max(0, lastSyncedRevision)
        self.lastSyncedAt = lastSyncedAt
        self.lastAttemptedAt = lastAttemptedAt
        self.retryAfterUntil = retryAfterUntil
        self.lastErrorCode = lastErrorCode
    }

    /// バックオフ期限を過ぎており問い合わせ可能かどうかを判定します。
    ///
    /// 責務: `retryAfterUntil` に基づきPublic DB再照会の可否を返します。
    /// - Parameter now: 現在日時。
    /// - Returns: 再照会可能であれば `true`。
    public func canAttempt(at now: Date) -> Bool {
        guard let retryAfterUntil else { return true }
        return now >= retryAfterUntil
    }

    /// TTL超過または未試行のため自動同期を実行すべきかを判定します。
    ///
    /// 責務: バックオフ期限と最終試行日時から24時間TTLベースの自動同期要否を返します。
    /// - Parameters:
    ///   - now: 現在日時。
    ///   - ttl: 再同期を抑止するTTL秒数（既定24時間）。
    /// - Returns: 自動同期すべきであれば `true`。
    public func shouldAutoSync(at now: Date, ttl: TimeInterval = Self.defaultStaleTTL) -> Bool {
        guard canAttempt(at: now) else { return false }
        guard let lastAttemptedAt else { return true }
        return now.timeIntervalSince(lastAttemptedAt) >= ttl
    }
}
