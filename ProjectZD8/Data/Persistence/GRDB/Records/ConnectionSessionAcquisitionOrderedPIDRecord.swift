import GRDB

/// 1件のPID要求順位置を保持する永続化行です。
nonisolated struct ConnectionSessionAcquisitionOrderedPIDRecord: Codable, FetchableRecord, PersistableRecord {
    /// PID要求順テーブル名です。
    static let databaseTableName = "connection_session_acquisition_ordered_pids"

    /// 親接続セッションIDです。
    let sessionID: String
    /// 0から始まる要求順位置です。
    let ordinal: Int
    /// OBD Service番号です。
    let service: Int
    /// Service内PID番号（`0...65535`）です。
    let pid: Int
    /// 送信先11bit CANヘッダーです。標準PIDでは `nil` です。
    let header: Int?
    /// 複合外部キー構成用の送信ヘッダー整数です（未指定時は `-1`）。
    let headerKey: Int
}
