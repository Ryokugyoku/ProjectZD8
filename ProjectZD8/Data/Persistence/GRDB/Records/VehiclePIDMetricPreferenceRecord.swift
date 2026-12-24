import Foundation
import GRDB
import ZD8Domain

/// `vehicle_pid_metric_preferences` テーブルと `CanonicalMetricPreference` を相互変換するレコードです。
nonisolated struct VehiclePIDMetricPreferenceRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "vehicle_pid_metric_preferences"

    /// 車両ID文字列（小文字UUID）です。
    let vehicleID: String
    /// 共通指標キーです。
    let canonicalMetricKey: String
    /// 優先採用するOBD Service番号です。
    let preferredService: Int
    /// 優先採用するOBD PID/DID番号（`0...65535`）です。
    let preferredPID: Int
    /// 優先採用する11bit CANヘッダーです。標準PIDでは `nil` です。
    let preferredHeader: Int?
    /// 最終更新日時です。
    let updatedAt: Date

    /// Domainの手動採用元選択から永続化レコードを生成します。
    ///
    /// 責務: `CanonicalMetricPreference` をSQLite列型へ損失なく写像します。
    /// - Parameter preference: 永続化する手動採用元選択。
    init(preference: CanonicalMetricPreference) {
        vehicleID = preference.vehicleID.uuidString.lowercased()
        canonicalMetricKey = preference.canonicalMetricKey
        preferredService = Int(preference.preferredRequest.service)
        preferredPID = Int(preference.preferredRequest.pid)
        preferredHeader = preference.preferredRequest.header.map(Int.init)
        updatedAt = preference.updatedAt
    }

    /// 永続化列をDomainの手動採用元選択へ変換します。
    ///
    /// 責務: 車両UUID・共通指標キー・Service/PID/11bitヘッダーの範囲を検証してDomain値型へ復元します。
    /// - Returns: 全列が有効な場合の `CanonicalMetricPreference`。範囲外または不正値の場合は `nil`。
    func makeDomainPreference() -> CanonicalMetricPreference? {
        let trimmedKey = canonicalMetricKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty,
              let uuid = UUID(uuidString: vehicleID),
              let service = UInt8(exactly: preferredService),
              let pid = UInt16(exactly: preferredPID),
              let decodedHeader = Self.decodeCANHeader(preferredHeader) else {
            return nil
        }
        return CanonicalMetricPreference(
            vehicleID: uuid,
            canonicalMetricKey: trimmedKey,
            preferredRequest: OBDPIDRequest(service: service, pid: pid, header: decodedHeader),
            updatedAt: updatedAt
        )
    }

    /// 保存済み任意CANヘッダーを11bit範囲（`0...0x7FF`）で復号します。
    ///
    /// 責務: `NULL` は `.some(nil)`、範囲内は `.some(UInt16)`、範囲外は不正を示す `nil` へ変換します。
    /// - Parameter rawHeader: SQLiteに保存されたヘッダー整数。
    /// - Returns: 復号結果。範囲外時は `nil`。
    private static func decodeCANHeader(_ rawHeader: Int?) -> UInt16?? {
        guard let rawHeader else { return .some(nil) }
        guard let value = UInt16(exactly: rawHeader), value <= 0x7FF else { return nil }
        return .some(value)
    }
}
