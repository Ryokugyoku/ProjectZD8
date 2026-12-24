import GRDB
import ZD8Domain

extension GRDBConnectionSessionAcquisitionRepository {
    /// 取得要求順のSQLite行が指定 `OBDPIDRequest`（16bit `pid`・`header` 含む）と一致するかを判定します。
    ///
    /// 責務: `service`, `pid`, `header`, `headerKey` のすべてを照合して異なるECUの同DID衝突を防止します。
    /// - Parameters:
    ///   - row: `connection_session_acquisition_ordered_pids` から取得したSQLite行。
    ///   - request: 照合するOBD要求識別子。
    /// - Returns: 全識別要素が一致する場合は `true`。
    static func orderedRowMatches(_ row: Row, request: OBDPIDRequest) -> Bool {
        let service: Int = row["service"]
        let pid: Int = row["pid"]
        let header: Int? = row["header"]
        let headerKey: Int = row["headerKey"]
        let expectedHeaderKey = request.header.map(Int.init) ?? -1
        return service == Int(request.service)
            && pid == Int(request.pid)
            && header == request.header.map(Int.init)
            && headerKey == expectedHeaderKey
    }

    /// Domain要求識別子から取得要求順レコードを生成します。
    ///
    /// 責務: 16bit `pid` および任意送信ヘッダーの `header` / `headerKey` を永続化行へ設定します。
    /// - Parameters:
    ///   - sessionID: 親接続セッションのDBキー。
    ///   - ordinal: 0始まりの要求順位置。
    ///   - request: 保存するOBD要求識別子。
    /// - Returns: 挿入可能な要求順レコード。
    static func makeOrderedPIDRecord(
        sessionID: String,
        ordinal: Int,
        request: OBDPIDRequest
    ) -> ConnectionSessionAcquisitionOrderedPIDRecord {
        let header = request.header.map(Int.init)
        return ConnectionSessionAcquisitionOrderedPIDRecord(
            sessionID: sessionID,
            ordinal: ordinal,
            service: Int(request.service),
            pid: Int(request.pid),
            header: header,
            headerKey: header ?? -1
        )
    }

    /// 取得要求順レコードをDomain `OBDPIDRequest` へ復元します。
    ///
    /// 責務: 16bit `pid` と11bit CANヘッダーおよび `headerKey` 整合性を検証して要求識別子へ戻します。
    /// - Parameter record: 復元対象の要求順レコード。
    /// - Returns: 検証済みの `OBDPIDRequest`。
    /// - Throws: 範囲外または `header` / `headerKey` 不整合時は `ConnectionSessionAcquisitionRepositoryError.unavailable`。
    static func makeDomainOrderedRequest(
        _ record: ConnectionSessionAcquisitionOrderedPIDRecord
    ) throws -> OBDPIDRequest {
        try makeDomainRequest(
            service: record.service,
            pid: record.pid,
            header: record.header,
            headerKey: record.headerKey
        )
    }

    /// 取得PID定義レコードの識別子列をDomain `OBDPIDRequest` へ復元します。
    ///
    /// 責務: `pid` の16bit範囲と11bit CANヘッダーの整合性を検証して要求識別子へ戻します。
    /// - Parameter record: 復元対象のPID定義スナップショットレコード。
    /// - Returns: 検証済みの `OBDPIDRequest`。
    /// - Throws: 範囲外または `header` / `headerKey` 不整合時は `ConnectionSessionAcquisitionRepositoryError.unavailable`。
    static func makeDomainDefinitionRequest(
        _ record: ConnectionSessionAcquisitionPIDDefinitionRecord
    ) throws -> OBDPIDRequest {
        try makeDomainRequest(
            service: record.service,
            pid: record.pid,
            header: record.header,
            headerKey: record.headerKey
        )
    }

    /// 2件の `OBDPIDRequest` の決定的ソート順（Service・PID・送信ヘッダー昇順）を判定します。
    ///
    /// 責務: 異なるECUに同DIDが存在する場合でも一意な正準順序を返します。
    /// - Parameters:
    ///   - lhs: 左側の要求識別子。
    ///   - rhs: 右側の要求識別子。
    /// - Returns: 左側が正準順で先なら `true`。
    static func requestPrecedes(_ lhs: OBDPIDRequest, _ rhs: OBDPIDRequest) -> Bool {
        let lhsKey = (lhs.service, lhs.pid, lhs.header.map(Int.init) ?? -1)
        let rhsKey = (rhs.service, rhs.pid, rhs.header.map(Int.init) ?? -1)
        return lhsKey < rhsKey
    }

    /// 永続化された識別列群を検証し `OBDPIDRequest` を構築します。
    ///
    /// 責務: Service (8bit)、PID (16bit)、CANヘッダー (11bit) の整合チェックを一元化します。
    private static func makeDomainRequest(
        service: Int,
        pid: Int,
        header: Int?,
        headerKey: Int
    ) throws -> OBDPIDRequest {
        guard let decodedService = UInt8(exactly: service),
              let decodedPID = UInt16(exactly: pid) else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        let decodedHeader = try decodeCANHeader(header: header, headerKey: headerKey)
        return OBDPIDRequest(service: decodedService, pid: decodedPID, header: decodedHeader)
    }

    /// 保存済みヘッダー列と `headerKey` の整合性を検証して11bit CANヘッダーを復号します。
    ///
    /// 責務: `NULL` は `-1` と一致する場合のみ `nil`、非 `NULL` は11bit範囲かつ `headerKey` 一致時のみ許可します。
    private static func decodeCANHeader(header: Int?, headerKey: Int) throws -> UInt16? {
        guard let header else {
            guard headerKey == -1 else {
                throw ConnectionSessionAcquisitionRepositoryError.unavailable
            }
            return nil
        }
        guard headerKey == header,
              let value = UInt16(exactly: header),
              value <= 0x7FF else {
            throw ConnectionSessionAcquisitionRepositoryError.unavailable
        }
        return value
    }
}
