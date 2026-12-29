/// OBD-II 故障コード（DTC）の取得サービス種別を表します。
nonisolated public enum DiagnosticTroubleCodeKind: String, Codable, Equatable, Hashable, Sendable, CaseIterable {
    /// 確定故障コード（Service 03 / Confirmed DTC）です。
    case confirmed
    /// 保留故障コード（Service 07 / Pending DTC）です。
    case pending
    /// 永続故障コード（Service 0A / Permanent DTC）です。
    case permanent

    /// OBD-II 要求時に送信する Service バイト値です。
    public var requestServiceByte: UInt8 {
        switch self {
        case .confirmed: 0x03
        case .pending: 0x07
        case .permanent: 0x0A
        }
    }

    /// ECU からの正応答ヘッダ（要求 Service + `0x40`）に含まれるバイト値です。
    public var responseServiceByte: UInt8 {
        switch self {
        case .confirmed: 0x43
        case .pending: 0x47
        case .permanent: 0x4A
        }
    }

    /// ELM327 へ送信する 16 進コマンド文字列です。
    public var commandText: String {
        switch self {
        case .confirmed: "03"
        case .pending: "07"
        case .permanent: "0A"
        }
    }

    /// 要求 Service バイト値から DTC 種別を生成します。
    ///
    /// 責務: OBD-II 読取専用サービス（`0x03` / `0x07` / `0x0A`）を対応する種別へ変換します。
    /// - Parameter requestServiceByte: 要求 Service 番号。
    public init?(requestServiceByte: UInt8) {
        switch requestServiceByte {
        case 0x03: self = .confirmed
        case 0x07: self = .pending
        case 0x0A: self = .permanent
        default: return nil
        }
    }

    /// 正応答 Service バイト値から DTC 種別を生成します。
    ///
    /// 責務: ECU からの正応答先頭バイト（`0x43` / `0x47` / `0x4A`）を対応する種別へ変換します。
    /// - Parameter responseServiceByte: 正応答 Service 番号。
    public init?(responseServiceByte: UInt8) {
        switch responseServiceByte {
        case 0x43: self = .confirmed
        case 0x47: self = .pending
        case 0x4A: self = .permanent
        default: return nil
        }
    }
}
