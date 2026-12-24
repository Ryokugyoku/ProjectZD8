import ZD8Domain

/// ELM/STN 応答文字列を詳細解析した構造化結果です。
nonisolated enum ELM327PIDParseOutcome: Equatable, Sendable {
    /// 要求と一致する正応答データバイトを受信しました。
    case responded([UInt8])
    /// ECUから否定応答（NRC）を受信しました。
    case negativeResponse(OBDPIDNegativeResponseCode)
    /// `NO DATA` を受信しました。
    case noData
    /// アダプターがコマンドまたはバス通信を拒否しました。
    case rejected
    /// 応答形式・ISO-TPフレーム連続性・ペイロード長が不正です。
    case malformed

    /// 車種専用PID通信のTransport観測結果へ変換します。
    var specificTransportOutcome: OBDPIDSpecificTransportOutcome {
        switch self {
        case .responded(let payload): .responded(payload)
        case .negativeResponse(let code): .negativeResponse(code)
        case .noData: .noData
        case .rejected: .rejected
        case .malformed: .malformed
        }
    }
}
