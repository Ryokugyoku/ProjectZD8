import Foundation
import GRDB
import ZD8Domain

/// `vehicle_pid_probe_outcomes` テーブルとPID候補ごとの確定プローブ結果を相互変換します。
nonisolated struct VehiclePIDProbeOutcomeRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "vehicle_pid_probe_outcomes"

    /// 車両ID文字列（小文字UUID）です。
    let vehicleID: String
    /// OBD Service番号です。
    let service: Int
    /// Service内PID番号（`0...65535`）です。
    let pid: Int
    /// 送信先11bit CANヘッダーです。標準PIDでは `nil` です。
    let header: Int?
    /// 主キー構成用の送信ヘッダー整数です（未指定時は `-1`）。
    let headerKey: Int
    /// 確定したプローブ結果種別文字列です。
    let outcomeKind: String
    /// 確定時点のマスタ改訂番号です。
    let probedRevision: Int
    /// 確定日時です。
    let probedAt: Date

    /// Domainプローブ結果をSQLite行へ変換します。
    ///
    /// 責務: 1件の車両×PID候補プローブ確定結果をSQLite列型へ写像します。
    /// - Parameter outcome: 永続化する確定プローブ結果。
    init(outcome: VehiclePIDProbeOutcome) {
        vehicleID = outcome.vehicleID.rawValue.uuidString.lowercased()
        service = Int(outcome.request.service)
        pid = Int(outcome.request.pid)
        header = outcome.request.header.map(Int.init)
        headerKey = header ?? -1
        outcomeKind = outcome.outcomeKind.rawValue
        probedRevision = outcome.probedRevision
        probedAt = outcome.probedAt
    }

    /// SQLite行をDomainプローブ結果へ復元します。
    ///
    /// 責務: 検証済みSQLite列をPID候補ごとの確定プローブ結果へ写像します。
    /// - Returns: 全識別子と種別が有効な場合のDomain値。不正時は `nil`。
    func makeDomainOutcome() -> VehiclePIDProbeOutcome? {
        guard let uuid = UUID(uuidString: vehicleID),
              let service = UInt8(exactly: service),
              let pid = UInt16(exactly: pid),
              let decodedHeader = Self.decodeHeader(header: header, headerKey: headerKey),
              let kind = VehiclePIDProbeOutcomeKind(rawValue: outcomeKind),
              probedRevision >= 0 else {
            return nil
        }
        return VehiclePIDProbeOutcome(
            vehicleID: VehicleID(rawValue: uuid),
            request: OBDPIDRequest(service: service, pid: pid, header: decodedHeader),
            outcomeKind: kind,
            probedRevision: probedRevision,
            probedAt: probedAt
        )
    }

    /// 保存済みヘッダー列と `headerKey` を検証して復号します。
    ///
    /// 責務: 11bit範囲と `header` / `headerKey` の整合性を検証します。
    /// - Parameters:
    ///   - header: 保存された任意ヘッダー値。
    ///   - headerKey: 主キー構成用整数。
    /// - Returns: `NULL` は `.some(nil)`、有効値は `.some(UInt16)`、不正時は `nil`。
    private static func decodeHeader(header: Int?, headerKey: Int) -> UInt16?? {
        guard let header else {
            return headerKey == -1 ? .some(nil) : nil
        }
        guard headerKey == header,
              let value = UInt16(exactly: header),
              value <= 0x7FF else {
            return nil
        }
        return .some(value)
    }
}
