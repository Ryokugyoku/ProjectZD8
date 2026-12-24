import Foundation
import GRDB
import ZD8Domain

/// `public_pid_master_sync_states` テーブルとPublic DB同期状態を相互変換します。
nonisolated struct PublicPIDMasterSyncStateRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "public_pid_master_sync_states"

    /// 正規化済み車両型式コードです。
    let vehicleModelCode: String
    /// 反映済み連続最大改訂番号です。
    let lastSyncedRevision: Int
    /// 最終同期成功日時です。
    let lastSyncedAt: Date?
    /// 最終問い合わせ試行日時です。
    let lastAttemptedAt: Date?
    /// バックオフ期限日時です。
    let retryAfterUntil: Date?
    /// 直近の失敗コードです。
    let lastErrorCode: String?

    /// Domain同期状態をSQLite行へ変換します。
    ///
    /// 責務: 1件の型式別Public DB同期状態をSQLite列型へ写像します。
    /// - Parameter state: 永続化する同期状態。
    init(state: PublicPIDMasterSyncState) {
        vehicleModelCode = state.vehicleModelCode
        lastSyncedRevision = state.lastSyncedRevision
        lastSyncedAt = state.lastSyncedAt
        lastAttemptedAt = state.lastAttemptedAt
        retryAfterUntil = state.retryAfterUntil
        lastErrorCode = state.lastErrorCode
    }

    /// SQLite行をDomain同期状態へ復元します。
    ///
    /// 責務: 検証済みSQLite列を型式別Public DB同期状態へ写像します。
    /// - Returns: 型式コードと改訂番号が有効な場合のDomain同期状態。不正時は `nil`。
    func makeDomainState() -> PublicPIDMasterSyncState? {
        guard !vehicleModelCode.isEmpty, lastSyncedRevision >= 0 else {
            return nil
        }
        return PublicPIDMasterSyncState(
            vehicleModelCode: vehicleModelCode,
            lastSyncedRevision: lastSyncedRevision,
            lastSyncedAt: lastSyncedAt,
            lastAttemptedAt: lastAttemptedAt,
            retryAfterUntil: retryAfterUntil,
            lastErrorCode: lastErrorCode
        )
    }
}
