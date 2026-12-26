import Foundation
import GRDB
import ZD8Domain

/// `pid_discovery_snapshots` テーブルとDomain探索候補を相互変換するレコードです。
nonisolated struct PIDDiscoverySnapshotRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "pid_discovery_snapshots"

    /// 所有するAppleアカウント識別子です。
    let accountIdentifier: String
    /// 対象の車両識別子（小文字UUID文字列）です。
    let vehicleID: String
    /// OBD要求のService番号（`1`, `33`, `34`）です。
    let service: Int
    /// Service内のPIDまたはDID番号です。
    let pid: Int
    /// 送信先ECUの11bit CANヘッダーです。
    let header: Int?
    /// 複合主キー構成用の送信ヘッダー整数です（未指定時は `-1`）。
    let headerKey: Int
    /// 受信フィルタ用11bit CANヘッダーです。
    let responseHeader: Int?
    /// 複合主キー構成用の受信ヘッダー整数です（未指定時は `-1`）。
    let responseHeaderKey: Int
    /// 観測履歴内に現れた異なるペイロード値の総数です。
    let distinctValueCount: Int
    /// 隣接サンプル間の変化回数です。
    let changeCount: Int
    /// 観測した総サンプル数です。
    let sampleCount: Int
    /// 直近に観測された生応答バイト列のBLOBデータです。
    let latestHexPayload: Data
    /// 個別選択サンプリング対象として選択されているかどうかです。
    let isSelectedForSampling: Bool
    /// 最終観測日時です。
    let lastObservedAt: Date

    /// Domain探索候補から永続化レコードを生成します。
    ///
    /// 責務: 1件の `PIDDiscoveryCandidate` をアカウント・車両スコープ付きのSQLite行型へ写像します。
    /// - Parameters:
    ///   - candidate: 永続化する探索候補。
    ///   - accountIdentifier: 所有するAppleアカウント識別子。
    ///   - vehicleID: 対象の車両識別子。
    init(
        candidate: PIDDiscoveryCandidate,
        accountIdentifier: String,
        vehicleID: VehicleID
    ) {
        self.accountIdentifier = accountIdentifier
        self.vehicleID = vehicleID.rawValue.uuidString.lowercased()
        service = Int(candidate.service)
        pid = Int(candidate.pid)
        let resolvedHeader = candidate.header.map(Int.init)
        let resolvedResponseHeader = candidate.responseHeader.map(Int.init)
        header = resolvedHeader
        headerKey = resolvedHeader ?? -1
        responseHeader = resolvedResponseHeader
        responseHeaderKey = resolvedResponseHeader ?? -1
        distinctValueCount = candidate.distinctValueCount
        changeCount = candidate.changeCount
        sampleCount = candidate.sampleCount
        latestHexPayload = Data(candidate.latestHexPayload)
        isSelectedForSampling = candidate.isSelectedForSampling
        lastObservedAt = candidate.lastObservedAt
    }

    /// レコードをDomain探索候補へ変換します。
    ///
    /// 責務: Service別PID範囲・11bit CANヘッダー整合・非負カウント値を検証して `PIDDiscoveryCandidate` を復元します。
    /// - Returns: 全識別子および統計値が有効な場合の探索候補。不正時は `nil`。
    func makeDomainCandidate() -> PIDDiscoveryCandidate? {
        guard hasValidScopeAndCounts,
              let target = decodeServiceAndPID(),
              let decodedHeader = Self.decodeCANHeader(header, key: headerKey),
              let decodedResponseHeader = Self.decodeCANHeader(responseHeader, key: responseHeaderKey) else {
            return nil
        }
        return PIDDiscoveryCandidate(
            service: target.service,
            pid: target.pid,
            header: decodedHeader,
            responseHeader: decodedResponseHeader,
            distinctValueCount: distinctValueCount,
            changeCount: changeCount,
            sampleCount: sampleCount,
            latestHexPayload: Array(latestHexPayload),
            isSelectedForSampling: isSelectedForSampling,
            lastObservedAt: lastObservedAt
        )
    }

    /// アカウント・車両UUIDおよび変化統計カウントが有効範囲にあるか判定します。
    ///
    /// 責務: 空アカウントID、不正車両UUID文字列、負の統計カウントを弾きます。
    private var hasValidScopeAndCounts: Bool {
        !accountIdentifier.isEmpty
            && UUID(uuidString: vehicleID) != nil
            && distinctValueCount >= 0
            && changeCount >= 0
            && sampleCount >= 0
    }

    /// 読取専用Service番号およびService別PIDバイト幅制約（`0x01`/`0x21` は `<= 0xFF`）を復号します。
    ///
    /// 責務: `service` と `pid` の型変換およびC-4範囲整合を検査します。
    /// - Returns: 有効な `(service, pid)` 組。範囲外時は `nil`。
    private func decodeServiceAndPID() -> (service: UInt8, pid: UInt16)? {
        guard let decodedService = UInt8(exactly: service),
              PIDDefinitionValidationPolicy.allowedReadOnlyServices.contains(decodedService),
              let decodedPID = UInt16(exactly: pid) else {
            return nil
        }
        let isWithinRange = decodedService == 0x22 || decodedPID <= 0xFF
        return isWithinRange ? (decodedService, decodedPID) : nil
    }

    /// 保存済み任意CANヘッダーと正規化キーの整合性を検証して復号します。
    ///
    /// 責務: `NULL` と `-1` の一致および `0...0x7FF` 範囲を検査します。
    /// - Parameters:
    ///   - rawHeader: 保存されたヘッダー値。
    ///   - key: 正規化キー整数。
    /// - Returns: 整合済みヘッダー。不正時は `nil`。
    private static func decodeCANHeader(_ rawHeader: Int?, key: Int) -> UInt16?? {
        guard let rawHeader else { return key == -1 ? .some(nil) : nil }
        guard key == rawHeader, let value = UInt16(exactly: rawHeader), value <= 0x7FF else { return nil }
        return .some(value)
    }
}
