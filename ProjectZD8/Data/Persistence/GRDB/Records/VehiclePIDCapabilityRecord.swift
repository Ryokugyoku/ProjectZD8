import Foundation
import GRDB
import ZD8Domain

/// `vehicle_pid_capabilities` と車両別対応PID設定を相互変換します。
nonisolated struct VehiclePIDCapabilityRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "vehicle_pid_capabilities"
    /// 車両ID文字列です。
    let vehicleID: String
    /// OBD Service番号です。
    let service: Int
    /// Service内PID番号（`0...65535`）です。
    let pid: Int
    /// 送信先11bit CANヘッダーです。標準PIDでは `nil` です。
    let header: Int?
    /// 主キー構成用の送信ヘッダー整数です（未指定時は `-1`）。
    let headerKey: Int
    /// 継続収集の有効状態です。
    let isCollectionEnabled: Bool
    /// 対応確認日時です。
    let discoveredAt: Date

    /// Domain設定を永続化列へ変換します。
    ///
    /// 責務: 1件の車両別対応PID設定（16bit `pid` と任意送信ヘッダー含む）をSQLite列型へ写像します。
    /// - Parameter capability: 永続化する対応PID設定。
    init(capability: VehiclePIDCapability) {
        vehicleID = capability.id.vehicleID.rawValue.uuidString.lowercased()
        service = Int(capability.id.request.service)
        pid = Int(capability.id.request.pid)
        header = capability.id.request.header.map(Int.init)
        headerKey = header ?? -1
        isCollectionEnabled = capability.isCollectionEnabled
        discoveredAt = capability.discoveredAt
    }

    /// 永続化列をDomain設定へ変換します。
    ///
    /// 責務: 検証済みSQLite列を車両別対応PID設定へ写像します。
    /// - Returns: 識別子が有効な場合のDomain設定。範囲外やヘッダーキー不整合時は `nil`。
    func makeDomainCapability() -> VehiclePIDCapability? {
        guard let uuid = UUID(uuidString: vehicleID),
              let service = UInt8(exactly: service),
              let pid = UInt16(exactly: pid),
              let decodedHeader = Self.decodeHeader(header: header, headerKey: headerKey) else {
            return nil
        }
        return VehiclePIDCapability(
            vehicleID: VehicleID(rawValue: uuid),
            request: OBDPIDRequest(service: service, pid: pid, header: decodedHeader),
            isCollectionEnabled: isCollectionEnabled,
            discoveredAt: discoveredAt
        )
    }

    /// 保存済みヘッダー列と主キー構成用 `headerKey` の整合性を検証して復号します。
    ///
    /// 責務: 11bit範囲チェックと `header` / `headerKey` の整合検証を行います。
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
