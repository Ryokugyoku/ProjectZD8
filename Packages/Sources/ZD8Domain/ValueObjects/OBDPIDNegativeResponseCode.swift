/// UDS 否定応答（NRC: `0x7F <service> <nrc>`）の構造化表現です。
nonisolated public enum OBDPIDNegativeResponseCode: Equatable, Hashable, Codable, Sendable {
    /// サービス非対応（NRC `0x11`）です。
    case serviceNotSupported
    /// サブファンクション非対応（NRC `0x12`）です。
    case subFunctionNotSupported
    /// 実行条件不一致（NRC `0x22`、一時的・再試行対象）です。
    case conditionsNotCorrect
    /// 要求範囲外または要求DID非対応（NRC `0x31`）です。
    case requestOutOfRange
    /// 応答保留中（NRC `0x78`）です。
    case responsePending
    /// 既知分類以外のUDS否定応答コードです。
    case other(UInt8)

    /// 生のNRCバイト値から構造化ケースを生成します。
    ///
    /// 責務: 既知のUDS NRCバイト値を対応ケースへ写像し、未知値は `.other` として保持します。
    /// - Parameter rawByte: 受信したUDS否定応答の第3バイト。
    public init(rawByte: UInt8) {
        switch rawByte {
        case 0x11: self = .serviceNotSupported
        case 0x12: self = .subFunctionNotSupported
        case 0x22: self = .conditionsNotCorrect
        case 0x31: self = .requestOutOfRange
        case 0x78: self = .responsePending
        default: self = .other(rawByte)
        }
    }

    /// 対応するUDS NRCバイト値です。
    public var rawByte: UInt8 {
        switch self {
        case .serviceNotSupported: 0x11
        case .subFunctionNotSupported: 0x12
        case .conditionsNotCorrect: 0x22
        case .requestOutOfRange: 0x31
        case .responsePending: 0x78
        case .other(let byte): byte
        }
    }

    /// 永続的な非対応確定（`0x11` / `0x31`）として記録対象かどうかです。
    public var isPermanentUnsupported: Bool {
        self == .serviceNotSupported || self == .requestOutOfRange
    }
}
