/// Service 02（フリーズフレーム）の 1 PID 分に対する生応答状態を表します。
nonisolated public enum FreezeFrameRawPIDStatus: Equatable, Hashable, Codable, Sendable {
    /// Service 02 ヘッダ（`42 <PID> <FrameNo>`）を除いた生データバイト列を受信しました。
    case rawPayload([UInt8])
    /// `NO DATA` を受信しました（該当 PID 非応答またはデータなし）。
    case noData
    /// ECU から UDS 否定応答（NRC）を受信しました。
    case negativeResponse(OBDPIDNegativeResponseCode)
    /// 応答待機中にタイムアウトしました。
    case timedOut
    /// アダプターがコマンドを拒否しました。
    case rejected
    /// 応答形式またはバイト長が不正で解析できませんでした。
    case malformed

    /// 取得した生データバイト列です（未取得または異常時は `nil`）。
    public var rawPayload: [UInt8]? {
        if case .rawPayload(let payload) = self {
            return payload
        }
        return nil
    }
}
